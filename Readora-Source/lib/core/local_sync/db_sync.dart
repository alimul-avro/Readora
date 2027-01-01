import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'crypto.dart';
import 'lan_transport.dart';

typedef Row = Map<String, Object?>;

/// Runs SQL on the app's own database connection.
abstract interface class SyncDb {
  Future<List<Row>> select(String sql, [List<Object?> args = const []]);
  Future<void> execute(String sql, [List<Object?> args = const []]);

  /// Everything in [work] happens, or nothing. [work] must use the database it gets.
  Future<T> transaction<T>(Future<T> Function(SyncDb tx) work);
}

/// How one table takes part. Tables go in a list with parents before their children.
/// Primary keys, foreign keys and unique indexes are read from the database itself.
class SyncTable {
  const SyncTable(
    this.name, {
    this.natural = const [],
    this.fixedId = false,
    this.refs = const {},
    this.typedRefs = const {},
    this.local = const {},
    this.files = const {},
    this.numbers = const {},
    this.highest = const {},
    this.onlyKeys,
    this.hubWins = false,
  });
  final String name;

  /// Columns that say what a row is, such as the name of a unit. Two devices that each made
  /// such a row mean the same thing by it.
  final List<String> natural;

  /// The id itself means the same on all devices, as in a table with one row.
  final bool fixedId;

  /// Columns that hold an id of another table without a foreign key.
  final Map<String, String> refs;

  /// The same, where another column says which table it is.
  final Map<String, ({String type, Map<String, String> tables})> typedRefs;

  /// Columns that stay on the device.
  final Set<String> local;

  /// Columns with the path of a file, which travels too.
  final Set<String> files;

  /// Unique texts such as an invoice number. When two devices used the same one for different
  /// rows, one of them gets an ending.
  final Set<String> numbers;

  /// Counters. The higher one is right.
  final Set<String> highest;

  /// For settings: the only keys that travel.
  final Set<String>? onlyKeys;

  /// On the first connection, the device that is joined keeps its rows.
  final bool hubWins;
}

class _Ref {
  _Ref(this.table, this.onDelete);
  final String table, onDelete;
}

class _Table {
  _Table(this.spec, this.order);
  final SyncTable spec;
  final int order;
  final key = <String>[];
  final columns = <String>[];
  final required = <String>{};
  final refs = <String, _Ref>{};
  final uniques = <({List<String> columns, String? where})>[];

  /// What a new row gets in a column that stays on the device and can't be empty.
  final fill = <String, Object>{};
  bool intKey = false, hasCreated = false;
  String? stamp;
  String get name => spec.name;

  /// The number of the row stays on the device, and another one is used between devices.
  bool get ownIds => intKey && !spec.fixedId;
  Iterable<String> get sent => columns.where((c) => !spec.local.contains(c) && !(ownIds && key.single == c));

  /// A reference that the database itself doesn't check.
  bool loose(String column) => spec.typedRefs.containsKey(column) || refs[column]?.onDelete == 'NONE';
  Object get nobody => intKey ? 0 : '';
  String rid(String of) => key.map((k) => 'CAST($of${_q(k)} AS TEXT)').join("||'|'||");

  /// Finds one row through the index of its key, so that large tables stay fast.
  ({String sql, List<Object?> args}) at(String id) {
    final parts = key.length == 1 ? [id] : id.split('|');
    if (parts.length != key.length) return (sql: '${rid('')}=?', args: [id]);
    return (sql: key.map((k) => '${_q(k)}=?').join(' AND '), args: parts);
  }
}

String _q(String name) => '"${name.replaceAll('"', '""')}"';
String _s(String text) => "'${text.replaceAll("'", "''")}'";

/// Keeps a SQLite database equal to the one on another device, row by row. Triggers note every
/// change, so the app's own code stays as it is. The newest version of a row wins.
class DbSync implements LanData {
  DbSync({
    required this.db,
    required this.tables,
    required this.deviceName,
    required this.isPhone,
    required this.filesDir,
    this.filesRoot,
    this.afterApply,
    this.onApplied,
    this.pollEvery = const Duration(milliseconds: 700),
  });

  /// Gives the open database. It can be another one after the app restored a backup.
  final Future<SyncDb> Function() db;
  final List<SyncTable> tables;
  @override
  final String deviceName;
  @override
  final bool isPhone;
  final Directory filesDir;

  /// Set when the app stores paths that begin in this folder, with "/". [filesDir] is inside it.
  final Directory? filesRoot;
  final Duration pollEvery;

  /// Corrects stored totals after rows arrived, in the same transaction. It must only write
  /// values that differ, because each write goes back to the other device.
  final Future<void> Function(SyncDb tx, Set<String> tables)? afterApply;

  /// Rows arrived. The app should read its data again.
  void Function()? onApplied;

  /// The database was replaced by an older one, such as a restored backup.
  void Function()? onReplaced;

  /// For tests: the database refused a row.
  void Function(String table, Object error)? onRefused;

  final _changes = StreamController<void>.broadcast();
  final _sessions = <_DbSession>{};

  /// Tables whose rows are meant by a column without a foreign key.
  late final _loosely = {
    for (final t in tables) ...[...t.refs.values, for (final r in t.typedRefs.values) ...r.tables.values]
  };
  Timer? _poll;
  bool _polling = false;
  int seq = 0;
  Map<String, _Table>? _tables;

  /// Tables that got rows since the totals were corrected.
  final _toCorrect = <String>{};

  /// Files that this device offered, by their hash. Nothing else can be asked for.
  final _files = <String, String>{};
  final _hashes = <String, ({int size, DateTime time, String hash})>{};

  static const _now = "CAST((julianday('now')-2440587.5)*86400000 AS INTEGER)";

  /// A version is the time in milliseconds, then ten bits that differ between devices. So two
  /// devices never give different contents the same version.
  static const _bits = 1024;
  static const _dev = "(SELECT v FROM sync_state WHERE k='dev')";
  static const _fresh = '($_now*$_bits+$_dev)', _next = '(MAX($_now,updated/$_bits+1)*$_bits+$_dev)';
  int _device = 0;
  int _after(int updated) => max(DateTime.now().millisecondsSinceEpoch, updated ~/ _bits + 1) * _bits + _device;
  static const _nextSeq = "UPDATE sync_state SET v=v+1 WHERE k='seq'";
  static const _seq = "(SELECT v FROM sync_state WHERE k='seq')";

  @override
  Stream<void> get changes => _changes.stream;

  // Following changes

  /// Starts to follow changes, and catches up with what happened before.
  Future<void> prepare() async {
    final d = await db();
    await d.transaction((tx) async {
      await tx.execute('CREATE TABLE IF NOT EXISTS sync_state(k TEXT PRIMARY KEY, v INTEGER NOT NULL)');
      await tx.execute("INSERT INTO sync_state(k,v) SELECT 'seq',0 WHERE NOT EXISTS(SELECT 1 FROM sync_state WHERE k='seq')");
      // A new number each time, because a backup can bring the number of another device.
      _device = 1 + Random.secure().nextInt(_bits - 1);
      await tx.execute("DELETE FROM sync_state WHERE k='dev'");
      await tx.execute("INSERT INTO sync_state(k,v) VALUES('dev',?)", [_device]);
      await tx.execute('CREATE TABLE IF NOT EXISTS sync_rows(tbl TEXT NOT NULL, rid TEXT NOT NULL, uid TEXT, updated INTEGER NOT NULL, '
          'deleted INTEGER NOT NULL DEFAULT 0, seq INTEGER NOT NULL, merged TEXT, PRIMARY KEY(tbl,rid))');
      await tx.execute('CREATE UNIQUE INDEX IF NOT EXISTS sync_rows_uid ON sync_rows(tbl,uid)');
      await tx.execute('CREATE INDEX IF NOT EXISTS sync_rows_seq ON sync_rows(seq)');
      await tx.execute('CREATE TABLE IF NOT EXISTS sync_pending(tbl TEXT NOT NULL, uid TEXT NOT NULL, updated INTEGER NOT NULL, '
          'body TEXT, merged TEXT, PRIMARY KEY(tbl,uid))');
      final all = await _read(tx);
      for (final t in all.values) {
        await _follow(tx, t);
      }
      await _name(tx, all);
    });
    seq = await _readSeq(d) ?? 0;
  }

  /// Removes everything that [prepare] added. The app's data stays.
  Future<void> forget() async {
    final d = await db();
    await d.transaction((tx) async {
      for (final t in tables) {
        for (final w in ['i', 'u', 'd']) {
          await tx.execute('DROP TRIGGER IF EXISTS ${_q('sync_${w}_${t.name}')}');
        }
      }
      for (final t in ['sync_rows', 'sync_pending', 'sync_state']) {
        await tx.execute('DROP TABLE IF EXISTS $t');
      }
    });
    _tables = null;
    seq = 0;
  }

  static Future<int?> _readSeq(SyncDb d) async {
    final there = await d.select("SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_state'");
    if (there.isEmpty) return null;
    final r = await d.select("SELECT v FROM sync_state WHERE k='seq'");
    return r.isEmpty ? null : r.first['v'] as int;
  }

  /// The number of the last change, or null when this database isn't followed.
  Future<int?> readSeq() async => _readSeq(await db());

  Future<Map<String, _Table>> _read(SyncDb tx) async {
    final out = <String, _Table>{};
    for (final (i, spec) in tables.indexed) {
      final t = _Table(spec, i);
      final info = await tx.select('PRAGMA table_info(${_q(spec.name)})');
      if (info.isEmpty) throw StateError('No table ${spec.name}');
      final keys = info.where((c) => (c['pk'] as int) > 0).toList()..sort((a, b) => (a['pk'] as int).compareTo(b['pk'] as int));
      t.key.addAll(keys.map((c) => c['name'] as String));
      if (t.key.isEmpty) throw StateError('No key in ${spec.name}');
      t.intKey = keys.length == 1 && '${keys.single['type']}'.toUpperCase() == 'INTEGER';
      for (final c in info) {
        final name = c['name'] as String;
        t.columns.add(name);
        if (c['notnull'] == 1 || (c['pk'] as int) > 0) t.required.add(name);
        if (c['notnull'] == 1 && c['dflt_value'] == null && spec.local.contains(name)) {
          t.fill[name] = RegExp('INT|REAL|NUM|DEC|DOUB|FLOA|BOOL').hasMatch('${c['type']}'.toUpperCase()) ? 0 : '';
        }
      }
      t.hasCreated = t.columns.any((c) => c == 'created_at' || c == 'created_at_utc');
      for (final c in ['updated_at', 'updated_at_utc', 'created_at', 'created_at_utc']) {
        if (t.stamp == null && t.columns.contains(c)) t.stamp = c;
      }
      for (final f in await tx.select('PRAGMA foreign_key_list(${_q(spec.name)})')) {
        t.refs[f['from'] as String] = _Ref(f['table'] as String, '${f['on_delete']}'.toUpperCase());
      }
      for (final MapEntry(:key, :value) in spec.refs.entries) {
        t.refs[key] = _Ref(value, 'NONE');
      }
      for (final x in await tx.select('PRAGMA index_list(${_q(spec.name)})')) {
        if (x['unique'] != 1 || x['origin'] == 'pk') continue;
        final cols = [for (final c in await tx.select('PRAGMA index_info(${_q(x['name'] as String)})')) c['name'] as String?];
        if (cols.contains(null)) continue;
        String? where;
        if (x['partial'] == 1) {
          final sql = (await tx.select('SELECT sql FROM sqlite_master WHERE name=?', [x['name']])).first['sql'] as String;
          where = RegExp(r'\)\s*WHERE\s+(.*)$', caseSensitive: false, dotAll: true).firstMatch(sql)![1];
        }
        t.uniques.add((columns: cols.cast<String>(), where: where));
      }
      out[spec.name] = t;
    }
    for (final t in out.values) {
      // A parent that doesn't travel has other ids on the other device.
      for (final MapEntry(:key, :value) in t.refs.entries) {
        if (!out.containsKey(value.table) && !t.spec.local.contains(key)) {
          throw StateError('${t.name}.$key needs ${value.table}, which is not in the list');
        }
      }
    }
    return _tables = out;
  }

  static String _note(_Table t, String of, {required bool gone}) {
    final rid = t.rid('$of.'), n = _s(t.name);
    // Without "OR IGNORE": inside a trigger, SQLite replaces it by the rule of the outer statement.
    return '$_nextSeq; '
        'UPDATE sync_rows SET updated=$_next,deleted=${gone ? 1 : 0},merged=CASE WHEN uid IS NULL THEN merged END,seq=$_seq WHERE tbl=$n AND rid=$rid; '
        'INSERT INTO sync_rows(tbl,rid,updated,deleted,seq,merged) SELECT $n,$rid,$_fresh,${gone ? 1 : 0},$_seq,lower(hex(randomblob(16))) '
        'WHERE NOT EXISTS(SELECT 1 FROM sync_rows WHERE tbl=$n AND rid=$rid);';
  }

  Future<void> _follow(SyncDb tx, _Table t) async {
    final keys = t.spec.onlyKeys;
    String only(String of) => keys == null ? '' : '$of.${_q(t.key.single)} IN (${keys.map(_s).join(',')})';
    String when(String a, [String b = '']) {
      final parts = [a, b].where((x) => x.isNotEmpty);
      return parts.isEmpty ? '' : 'WHEN ${parts.map((x) => '($x)').join(' AND ')} ';
    }

    final n = _q(t.name);
    for (final w in ['i', 'u', 'd']) {
      await tx.execute('DROP TRIGGER IF EXISTS ${_q('sync_${w}_${t.name}')}');
    }
    final differs = {...t.sent, ...t.key}.map((c) => 'OLD.${_q(c)} IS NOT NEW.${_q(c)}').join(' OR ');
    await tx.execute('CREATE TRIGGER ${_q('sync_i_${t.name}')} AFTER INSERT ON $n ${when(only('NEW'))}BEGIN ${_note(t, 'NEW', gone: false)} END');
    await tx.execute('CREATE TRIGGER ${_q('sync_u_${t.name}')} AFTER UPDATE ON $n ${when(only('NEW'), differs)}BEGIN '
        'UPDATE sync_rows SET updated=$_next,deleted=1,seq=$_seq+1 '
        'WHERE tbl=${_s(t.name)} AND rid=${t.rid('OLD.')} AND ${t.rid('OLD.')}<>${t.rid('NEW.')}; '
        '${_note(t, 'NEW', gone: false)} END');
    await tx.execute('CREATE TRIGGER ${_q('sync_d_${t.name}')} AFTER DELETE ON $n ${when(only('OLD'))}BEGIN ${_note(t, 'OLD', gone: true)} END');

    // Rows from before. Their own dates say which device has the newer version.
    final c = t.stamp;
    final at = c == null
        ? '1'
        : "MAX(1,MIN($_now,CASE WHEN typeof(${_q(c)}) IN ('integer','real') THEN CAST(${_q(c)} AS INTEGER) "
            "ELSE COALESCE(CAST((julianday(${_q(c)})-2440587.5)*86400000 AS INTEGER),1) END))";
    await tx.execute(_nextSeq);
    await tx.execute('INSERT INTO sync_rows(tbl,rid,updated,deleted,seq) SELECT ${_s(t.name)},${t.rid('x.')},($at)*$_bits,0,$_seq FROM $n x '
        'WHERE ${keys == null ? '1' : only('x')} AND NOT EXISTS(SELECT 1 FROM sync_rows s WHERE s.tbl=${_s(t.name)} AND s.rid=${t.rid('x.')})');
    // Rows that went without a trace, as "INSERT OR REPLACE" can do.
    await tx.execute('UPDATE sync_rows SET deleted=1,updated=$_next,seq=$_seq WHERE tbl=${_s(t.name)} AND deleted=0 '
        'AND rid NOT IN (SELECT ${t.rid('x.')} FROM $n x)');
  }

  // Names between devices

  static String _hash(List<Object?> parts) => sha256.convert(utf8.encode(jsonEncode(parts))).toString().substring(0, 32);

  /// Gives new rows the name they have on all devices. For rows from before sync it follows from
  /// the row where possible, so that two devices with copies of one database agree. Later rows
  /// got a random one from the trigger, in the column "merged". Two devices can make rows with the
  /// same number in the same second.
  Future<void> _name(SyncDb tx, Map<String, _Table> all) async {
    for (final t in all.values) {
      final n = _s(t.name);
      if ((await tx.select('SELECT 1 FROM sync_rows WHERE tbl=$n AND uid IS NULL LIMIT 1')).isEmpty) continue;
      if (t.uniques.isNotEmpty && t.spec.onlyKeys == null) {
        // "INSERT OR REPLACE" can remove another row, and no trigger hears of it.
        final c = (await tx.select('SELECT (SELECT COUNT(*) FROM ${_q(t.name)}) AS a,(SELECT COUNT(*) FROM sync_rows WHERE tbl=$n AND deleted=0) AS b')).first;
        if (c['a'] != c['b']) {
          await tx.execute(_nextSeq);
          await tx.execute('UPDATE sync_rows SET deleted=1,merged=NULL,updated=$_next,seq=$_seq WHERE tbl=$n AND deleted=0 '
              'AND rid NOT IN (SELECT ${t.rid('x.')} FROM ${_q(t.name)} x)');
        }
      }
      // Nobody else has seen these.
      await tx.execute('DELETE FROM sync_rows WHERE tbl=$n AND uid IS NULL AND deleted=1');
      if (!t.ownIds && t.key.length == 1 && !t.refs.containsKey(t.key.single)) {
        await tx.execute('UPDATE sync_rows SET uid=rid,merged=NULL WHERE tbl=$n AND uid IS NULL');
        continue;
      }
      final rows = await tx.select('SELECT s.rid AS "sync rid",s.updated AS "sync updated",s.merged AS "sync name",x.* FROM sync_rows s '
          'JOIN ${_q(t.name)} x ON ${t.key.length == 1 ? 'x.${_q(t.key.single)}' : t.rid('x.')}=s.rid WHERE s.tbl=$n AND s.uid IS NULL');
      final natural = t.spec.natural.isNotEmpty ? t.spec.natural : (t.ownIds ? const <String>[] : t.key);
      for (final r in rows) {
        final rid = r['sync rid'] as String;
        String? uid;
        if (natural.isNotEmpty && natural.every((c) => r[c] != null)) {
          uid = _hash([t.name, for (final c in natural) await _outside(tx, all, t, c, r)]);
        } else if (r['sync name'] != null) {
          uid = r['sync name'] as String;
        } else if (t.ownIds) {
          final parents = [for (final c in t.refs.keys) if (t.required.contains(c)) c]..sort();
          if (t.hasCreated || parents.isNotEmpty) {
            uid = _hash([t.name, rid, r['created_at'] ?? r['created_at_utc'], for (final c in parents) await _outside(tx, all, t, c, r)]);
          }
        }
        uid ??= newId();
        final same = await tx.select('SELECT rid,updated,deleted FROM sync_rows WHERE tbl=? AND uid=?', [t.name, uid]);
        var updated = r['sync updated'] as int;
        if (same.isNotEmpty) {
          final old = same.first['rid'];
          if (same.first['deleted'] == 1) {
            // The same thing was deleted before and is made again, or "INSERT OR REPLACE" gave it a new number.
            updated = max(updated, _after(same.first['updated'] as int));
            await tx.execute('DELETE FROM sync_rows WHERE tbl=? AND rid=?', [t.name, old]);
          } else {
            uid = newId();
          }
        }
        await tx.execute('UPDATE sync_rows SET uid=?,updated=?,merged=NULL WHERE tbl=? AND rid=?', [uid, updated, t.name, rid]);
      }
    }
  }

  static String? _refTable(_Table t, String column, Row r) {
    final typed = t.spec.typedRefs[column];
    return typed != null ? typed.tables[r[typed.type]] : t.refs[column]?.table;
  }

  /// A value as other devices know it: the name of a row instead of its number here.
  Future<Object?> _outside(SyncDb tx, Map<String, _Table> all, _Table t, String column, Row r) async {
    final v = r[column], to = _refTable(t, column, r);
    if (v == null || to == null || !all[to]!.ownIds) return v;
    final s = await tx.select('SELECT uid FROM sync_rows WHERE tbl=? AND rid=? AND deleted=0', [to, '$v']);
    return s.isEmpty ? null : s.first['uid'];
  }

  // Sending

  Future<Map<String, Map<String, int>>> _versions() async => (await db()).transaction((tx) async {
        await _name(tx, _tables!);
        final out = <String, Map<String, int>>{};
        // A row that waits for its parent is here too. Otherwise nobody would say when it is deleted.
        for (final r in await tx.select('SELECT tbl,uid,updated FROM sync_rows UNION ALL SELECT tbl,uid,updated FROM sync_pending')) {
          final t = out[r['tbl'] as String] ??= {}, uid = r['uid'] as String;
          t[uid] = max(t[uid] ?? -1, r['updated'] as int);
        }
        return out;
      });

  /// Rows that changed after [after]: first the deleted ones with children before parents, then
  /// the others with parents before children.
  Future<({List<({String table, String uid, int updated, bool deleted})> rows, int seq})> _changedSince(int after) async =>
      (await db()).transaction((tx) async {
        final all = _tables!;
        await _name(tx, all);
        final rows = [
          for (final r in await tx.select('SELECT tbl,uid,updated,deleted FROM sync_rows WHERE seq>?', [after]))
            if (all.containsKey(r['tbl']))
              (table: r['tbl'] as String, uid: r['uid'] as String, updated: r['updated'] as int, deleted: r['deleted'] == 1)
        ];
        int place(({String table, String uid, int updated, bool deleted}) r) => r.deleted ? -1 - all[r.table]!.order : all[r.table]!.order;
        rows.sort((a, b) => place(a).compareTo(place(b)));
        return (rows: rows, seq: (await _readSeq(tx))!);
      });

  /// Packs rows as they are now. A row can be newer than when it was listed.
  Future<List<List<Object?>>> _export(List<({String table, String uid})> which) async => (await db()).transaction((tx) async {
        final all = _tables!, out = <List<Object?>>[];
        for (final w in which) {
          final t = all[w.table]!;
          final s = await tx.select('SELECT rid,updated,deleted,merged FROM sync_rows WHERE tbl=? AND uid=?', [w.table, w.uid]);
          if (s.isEmpty) continue;
          final m = s.first;
          var body = <Row>[];
          final at = t.at(m['rid'] as String);
          if (m['deleted'] == 0) body = await tx.select('SELECT * FROM ${_q(t.name)} WHERE ${at.sql}', at.args);
          if (body.isEmpty) {
            if (m['deleted'] == 0) {
              // Replaced without a trace.
              final now = _after(m['updated'] as int);
              await _stamp(tx, t, m['rid'] as String, w.uid, now, deleted: true);
              out.add([w.table, w.uid, now, null, null]);
            } else {
              out.add([w.table, w.uid, m['updated'], null, m['merged']]);
            }
            continue;
          }
          final r = body.first, values = <String, Object?>{};
          for (final c in t.sent) {
            final v = r[c];
            if (t.spec.files.contains(c) && v is String && v.isNotEmpty) {
              values[c] = _offer(_full(v));
            } else if (v is Uint8List) {
              values[c] = {'b': base64.encode(v)};
            } else {
              values[c] = await _outside(tx, all, t, c, r);
            }
          }
          out.add([w.table, w.uid, m['updated'], values, null]);
        }
        return out;
      });

  // Receiving

  Future<void> _stamp(SyncDb tx, _Table t, String rid, String uid, int updated, {bool deleted = false, String? merged}) async {
    await tx.execute(_nextSeq);
    await tx.execute('DELETE FROM sync_rows WHERE tbl=? AND (rid=? OR uid=?)', [t.name, rid, uid]);
    await tx.execute('INSERT INTO sync_rows(tbl,rid,uid,updated,deleted,seq,merged) VALUES(?,?,?,?,?,$_seq,?)',
        [t.name, rid, uid, updated, deleted ? 1 : 0, merged]);
  }

  static Future<Row?> _known(SyncDb tx, String table, String uid) async {
    final r = await tx.select('SELECT rid,uid,updated,deleted,merged FROM sync_rows WHERE tbl=? AND uid=?', [table, uid]);
    return r.isEmpty ? null : r.first;
  }

  /// Puts rows from another device in place. Returns the rows that are newer here, and the files
  /// that are missing. A row whose parent isn't here yet waits.
  Future<({List<({String table, String uid})> newer, Set<String> files})> _apply(List<_Incoming> rows, {required bool end}) async {
    final touched = <String>{}, newer = <({String table, String uid})>[], files = <String>{};
    await (await db()).transaction((tx) async {
      final all = _tables!;
      await _name(tx, all);
      for (final r in rows) {
        if (!all.containsKey(r.table)) throw const FormatException();
        final here = await _known(tx, r.table, r.uid);
        if (here != null && here['updated'] as int >= r.updated) {
          if (here['updated'] as int > r.updated) newer.add((table: r.table, uid: r.uid));
          continue;
        }
        await tx.execute('DELETE FROM sync_pending WHERE tbl=? AND uid=?', [r.table, r.uid]);
        await tx.execute('INSERT INTO sync_pending(tbl,uid,updated,body,merged) VALUES(?,?,?,?,?)',
            [r.table, r.uid, r.updated, r.values == null ? null : jsonEncode(r.values), r.merged]);
      }
      // Each round can make a parent for a row that waited, or free a parent that had children.
      var left = -1;
      while (true) {
        final wait = [
          for (final p in await tx.select('SELECT * FROM sync_pending'))
            if (all.containsKey(p['tbl']))
              _Incoming(p['tbl'] as String, p['uid'] as String, p['updated'] as int,
                  p['body'] == null ? null : jsonDecode(p['body'] as String) as Row, p['merged'] as String?)
        ];
        final stuck = wait.length == left;
        if (wait.isEmpty || (stuck && !end)) break;
        left = wait.length;
        wait.sort((a, b) {
          int place(_Incoming r) => r.values == null ? -1 - all[r.table]!.order : all[r.table]!.order;
          return place(a).compareTo(place(b));
        });
        for (final r in wait) {
          final t = all[r.table]!;
          final here = await _known(tx, r.table, r.uid);
          var done = here != null && (here['updated'] as int) >= r.updated;
          if (!done) done = r.values == null ? await _delete(tx, all, t, r, here, last: stuck) : await _tryPut(tx, all, t, r, here, files);
          if (!done) continue;
          touched.add(r.table);
          await tx.execute('DELETE FROM sync_pending WHERE tbl=? AND uid=?', [r.table, r.uid]);
        }
        if (stuck) break;
      }
      // Once, when all is there. Totals of half an exchange would be wrong, and would travel.
      _toCorrect.addAll(touched);
      if (end && _toCorrect.isNotEmpty) {
        await afterApply?.call(tx, _toCorrect);
        _toCorrect.clear();
      }
    });
    if (touched.isNotEmpty) onApplied?.call();
    return (newer: newer, files: files);
  }

  Future<bool> _delete(SyncDb tx, Map<String, _Table> all, _Table t, _Incoming r, Row? here, {required bool last}) async {
    if (here == null || here['deleted'] == 1) {
      await _stamp(tx, t, here?['rid'] as String? ?? 'x${r.uid}', r.uid, r.updated, deleted: true, merged: r.merged);
      return true;
    }
    final rid = here['rid'] as String;
    if (r.merged != null) {
      final into = await _known(tx, t.name, r.merged!);
      if (into != null && into['deleted'] == 0) {
        await _repoint(tx, all, t, rid, into['rid'] as String);
      } else if (!last) {
        return false;
      }
    }
    try {
      await _remove(tx, t, rid);
    } catch (_) {
      // Something here still needs this row.
      if (!last) return false;
      // It stays, and goes back to the device that deleted it.
      await _stamp(tx, t, rid, r.uid, _after(r.updated));
      return true;
    }
    await _stamp(tx, t, rid, r.uid, r.updated, deleted: true, merged: r.merged);
    return true;
  }

  static Future<void> _remove(SyncDb tx, _Table t, String rid) async {
    final at = t.at(rid);
    await tx.execute('DELETE FROM ${_q(t.name)} WHERE ${at.sql}', at.args);
  }

  /// One row that the database refuses waits, and doesn't hold up the others.
  Future<bool> _tryPut(SyncDb tx, Map<String, _Table> all, _Table t, _Incoming r, Row? here, Set<String> files) async {
    try {
      return await _put(tx, all, t, r, here, files);
    } on FormatException {
      rethrow;
    } catch (e) {
      onRefused?.call(r.table, e);
      return false;
    }
  }

  /// Returns false while a parent is missing.
  Future<bool> _put(SyncDb tx, Map<String, _Table> all, _Table t, _Incoming r, Row? here, Set<String> files) async {
    final alive = here != null && here['deleted'] == 0;
    final rid = alive ? here['rid'] as String : null;
    final at = rid == null ? null : t.at(rid);
    final old = at == null ? const <Row>[] : await tx.select('SELECT * FROM ${_q(t.name)} WHERE ${at.sql}', at.args);
    final values = <String, Object?>{};
    for (final c in t.sent) {
      if (!r.values!.containsKey(c)) continue;
      final v = r.values![c];
      final to = _refTable(t, c, r.values!);
      if (v == null) {
        values[c] = to != null && t.required.contains(c) ? all[to]!.nobody : null;
      } else if (t.spec.files.contains(c)) {
        final mine = old.isEmpty ? null : old.first[c] as String?;
        if (v is Map) {
          final hash = v['f'];
          if (hash is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
            values[c] = mine ?? (t.required.contains(c) ? '' : null); // The other device lost its file.
            continue;
          }
          if (mine != null && _hashOf(_full(mine)) == hash) {
            values[c] = mine;
            continue;
          }
          final e = '${v['e']}';
          final path = '${filesDir.path}${Platform.pathSeparator}$hash${RegExp(r'^[a-z0-9]{1,8}$').hasMatch(e) ? '.$e' : ''}';
          values[c] = filesRoot == null ? path : path.substring(filesRoot!.path.length + 1).replaceAll(r'\', '/');
          _files[hash] = path;
          if (!File(path).existsSync()) files.add(hash);
        } else {
          // A path of the other device would make this one offer a file that nobody chose.
          if (v != '') throw const FormatException();
          values[c] = v;
        }
      } else if (v is Map) {
        values[c] = base64.decode(v['b'] as String);
      } else if (to != null) {
        final parent = all[to]!;
        var p = await _known(tx, to, '$v');
        for (var i = 0; i < 20 && p != null && p['deleted'] == 1 && p['merged'] != null; i++) {
          p = await _known(tx, to, p['merged'] as String);
        }
        if (p == null || p['deleted'] == 1) {
          final gone = p != null && (t.loose(c) || (!t.required.contains(c) && t.refs[c]?.onDelete == 'SET NULL'));
          if (!gone) return false;
          values[c] = t.required.contains(c) ? parent.nobody : null;
        } else {
          values[c] = parent.intKey ? int.parse(p['rid'] as String) : p['rid'];
        }
      } else if (v is num || v is String) {
        values[c] = v;
      } else {
        throw const FormatException();
      }
    }

    var updated = r.updated;
    for (final c in t.spec.highest) {
      if (old.isEmpty || values[c] is! num || old.first[c] is! num) continue;
      if ((old.first[c] as num) > (values[c] as num)) {
        values[c] = old.first[c];
        updated = _after(r.updated); // Goes back with the higher number.
      }
    }

    for (final (columns: u, :where) in t.uniques) {
      if (!u.every((c) => values[c] != null)) continue;
      if (where != null) {
        final all = {...t.fill, if (old.isNotEmpty) ...old.first, ...values};
        final counts = await tx.select('SELECT 1 FROM (SELECT ${all.keys.map((c) => '? AS ${_q(c)}').join(',')}) WHERE $where', [...all.values]);
        if (counts.isEmpty) continue;
      }
      final others = await tx.select(
          'SELECT ${t.rid('')} AS "sync rid" FROM ${_q(t.name)} WHERE ${u.map((c) => '${_q(c)}=?').join(' AND ')}${where == null ? '' : ' AND ($where)'}',
          [for (final c in u) values[c]]);
      for (final o in others) {
        final other = o['sync rid'] as String;
        if (other == rid) continue;
        final m = await tx.select('SELECT uid,updated FROM sync_rows WHERE tbl=? AND rid=?', [t.name, other]);
        if (m.isEmpty) return false;
        final theirs = m.first['uid'] as String, number = u.where(t.spec.numbers.contains).firstOrNull;
        // Both devices must choose the same one, whichever row came first.
        final incomingYields = r.uid.compareTo(theirs) > 0;
        if (number != null) {
          final free = await _free(tx, t, u, number, values);
          if (incomingYields) {
            values[number] = free;
            updated = _after(r.updated);
          } else {
            await _write(tx, t, other, {number: free});
          }
        } else if (incomingYields) {
          // The same thing twice. The row here stays, with the newer contents.
          if (rid != null) {
            await _repoint(tx, all, t, rid, other);
            await _remove(tx, t, rid);
          }
          await _stamp(tx, t, rid ?? 'x${r.uid}', r.uid, _after(r.updated), deleted: true, merged: theirs);
          if (r.updated > (m.first['updated'] as int)) await _write(tx, t, other, values..removeWhere((c, _) => t.key.contains(c)));
          return true;
        } else {
          // The row here goes, after the new one took over what belongs to it. Its place must be
          // free first, so it gets a different value for a moment.
          final spare = u.firstWhere((c) => !t.refs.containsKey(c), orElse: () => '');
          if (spare.isEmpty || rid != null) {
            if (rid != null) await _repoint(tx, all, t, other, rid);
            await _remove(tx, t, other);
          } else {
            await _write(tx, t, other, {spare: 'merged ${newId()}'});
            final made = await _write(tx, t, null, values);
            await _stamp(tx, t, made, r.uid, updated);
            await _repoint(tx, all, t, other, made);
            await _remove(tx, t, other);
            await _stamp(tx, t, other, theirs, _after(max(m.first['updated'] as int, r.updated)), deleted: true, merged: r.uid);
            return true;
          }
          await _stamp(tx, t, other, theirs, _after(max(m.first['updated'] as int, r.updated)), deleted: true, merged: r.uid);
        }
      }
    }
    final made = await _write(tx, t, old.isEmpty ? null : rid, values);
    await _stamp(tx, t, made, r.uid, updated);
    return true;
  }

  static Future<String> _free(SyncDb tx, _Table t, List<String> index, String number, Row values) async {
    for (var i = 2;; i++) {
      final v = '${values[number]}-$i';
      final used = await tx.select('SELECT 1 FROM ${_q(t.name)} WHERE ${index.map((c) => '${_q(c)}=?').join(' AND ')}',
          [for (final c in index) c == number ? v : values[c]]);
      if (used.isEmpty) return v;
    }
  }

  /// Updates the row [rid], or makes a new one. Returns its id here.
  Future<String> _write(SyncDb tx, _Table t, String? rid, Row values) async {
    final cols = values.keys.toList();
    if (rid != null) {
      if (cols.isNotEmpty) {
        final at = t.at(rid);
        await tx.execute(
            'UPDATE ${_q(t.name)} SET ${cols.map((c) => '${_q(c)}=?').join(',')} WHERE ${at.sql}', [for (final c in cols) values[c], ...at.args]);
      }
      return t.ownIds ? rid : t.key.map((k) => '${values[k] ?? rid}').join('|');
    }
    final insert = {...t.fill, ...values};
    await tx.execute('INSERT INTO ${_q(t.name)}(${insert.keys.map(_q).join(',')}) VALUES(${insert.keys.map((_) => '?').join(',')})', [...insert.values]);
    if (!t.ownIds) return t.key.map((k) => '${values[k]}').join('|');
    // The trigger noted the new row last. last_insert_rowid() is not reliable through every driver.
    final r = await tx.select('SELECT rid FROM sync_rows WHERE tbl=? AND uid IS NULL ORDER BY seq DESC LIMIT 1', [t.name]);
    return r.first['rid'] as String;
  }

  /// Gives everything that belongs to one row to another.
  Future<void> _repoint(SyncDb tx, Map<String, _Table> all, _Table t, String from, String to) async {
    Object id(String rid) => t.intKey ? int.parse(rid) : rid;
    for (final c in all.values) {
      final cols = [
        for (final MapEntry(:key, :value) in c.refs.entries) if (value.table == t.name) (key, '', const <Object?>[]),
        for (final MapEntry(:key, :value) in c.spec.typedRefs.entries)
          for (final e in value.tables.entries) if (e.value == t.name) (key, ' AND ${_q(value.type)}=?', <Object?>[e.key]),
      ];
      for (final (col, and, args) in cols) {
        for (final r in await tx.select('SELECT ${c.rid('')} AS "sync rid" FROM ${_q(c.name)} WHERE ${_q(col)}=?$and', [id(from), ...args])) {
          final at = c.at(r['sync rid'] as String);
          try {
            await tx.execute('UPDATE ${_q(c.name)} SET ${_q(col)}=? WHERE ${at.sql}', [id(to), ...at.args]);
          } catch (_) {
            // The other row has the same child already.
          }
        }
      }
    }
  }

  // Files

  static const _maxFile = 25 * 1024 * 1024;

  String _full(String path) => filesRoot == null || path.isEmpty ? path : '${filesRoot!.path}${Platform.pathSeparator}$path';

  /// Without waiting, because it runs inside transactions, and some apps use one connection for
  /// these and for their own work.
  String? _hashOf(String path) {
    final f = File(path);
    try {
      final s = f.statSync();
      if (s.type != FileSystemEntityType.file || s.size > _maxFile) return null;
      final old = _hashes[path];
      if (old != null && old.size == s.size && old.time == s.modified) return old.hash;
      final hash = sha256.convert(f.readAsBytesSync()).toString();
      _hashes[path] = (size: s.size, time: s.modified, hash: hash);
      return hash;
    } on FileSystemException {
      return null;
    }
  }

  Object? _offer(String path) {
    final name = path.split(RegExp(r'[\\/]')).last, dot = name.lastIndexOf('.');
    final e = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    // A file that hasn't arrived here yet still has its hash as its name.
    final hash = _hashOf(path) ?? RegExp(r'^([0-9a-f]{64})(\.|$)').firstMatch(name)?[1];
    if (hash == null) return const {'f': null};
    _files[hash] = path;
    return {'f': hash, 'e': e};
  }

  Future<Uint8List?> _file(String hash) async {
    final path = _files[hash];
    if (path == null || _hashOf(path) != hash) return null;
    return File(path).readAsBytes();
  }

  Future<void> _saveFile(String hash, Uint8List data) async {
    final path = _files[hash];
    if (path == null || File(path).existsSync() || sha256.convert(data).toString() != hash) return;
    if (File(path).parent.absolute.path != filesDir.absolute.path) return;
    await filesDir.create(recursive: true);
    final part = File('$path.part');
    await part.writeAsBytes(data, flush: true);
    await part.rename(path);
    onApplied?.call();
  }

  // The network side

  /// The device that joins gives way where both have the same version or the same settings.
  @override
  Future<void> joined() async => (await db()).transaction((tx) async {
        await _name(tx, _tables!);
        await tx.execute('UPDATE sync_rows SET updated=updated-1');
        for (final t in tables.where((t) => t.hubWins)) {
          await tx.execute('UPDATE sync_rows SET updated=0 WHERE tbl=?', [t.name]);
        }
      });

  @override
  LanSession session(Future<void> Function(Uint8List message) send) {
    final s = _DbSession(this, send);
    _sessions.add(s);
    _poll ??= Timer.periodic(pollEvery, (_) => unawaited(_look()));
    return s;
  }

  Future<void> _look() async {
    if (_polling) return;
    _polling = true;
    try {
      final now = await _readSeq(await db());
      if (now == null || now < seq) {
        stop();
        onReplaced?.call();
      } else if (now != seq) {
        seq = now;
        _changes.add(null);
      }
    } catch (_) {
      // The app closed its database for a moment, as it does to restore a backup.
    } finally {
      _polling = false;
    }
  }

  /// Stops watching for changes until the next connection.
  void stop() {
    _poll?.cancel();
    _poll = null;
    _sessions.clear();
  }

  void close() {
    stop();
    _changes.close();
  }
}

class _Incoming {
  _Incoming(this.table, this.uid, this.updated, this.values, this.merged);

  factory _Incoming.read(Object? o) {
    final l = o as List;
    final uid = l[1] as String, updated = l[2] as int;
    if (uid.isEmpty || uid.length > 200 || updated < 0) throw const FormatException();
    return _Incoming(l[0] as String, uid, updated, (l[3] as Map?)?.cast<String, Object?>(), l[4] as String?);
  }
  final String table, uid;
  final int updated;
  final Row? values;
  final String? merged;
}

/// Exchanges rows over one connection.
class _DbSession implements LanSession {
  _DbSession(this.sync, this.send);
  final DbSync sync;
  final Future<void> Function(Uint8List message) send;

  /// The versions that the other device has.
  Map<String, Map<String, int>>? _known;
  int _sent = 0;
  final _again = <({String table, String uid})>{};
  bool _pushing = false, _more = false, _ended = false;
  static const _rows = 300, _size = 4 * 1024 * 1024;

  Future<void> _json(Map<String, Object?> m) => send(Uint8List.fromList([0, ...utf8.encode(jsonEncode(m))]));

  @override
  Future<void> start() async => _json({'t': 'have', 'v': await sync._versions()});

  @override
  Future<void> receive(Uint8List m) async {
    if (m.isEmpty) throw const FormatException();
    if (m[0] == 2) {
      if (m.length < 33) throw const FormatException();
      final hash = m.sublist(1, 33).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      return sync._saveFile(hash, Uint8List.sublistView(m, 33));
    }
    final j = jsonDecode(utf8.decode(Uint8List.sublistView(m, 1))) as Map<String, dynamic>;
    switch (j['t']) {
      case 'have':
        _known = {for (final MapEntry(:key, :value) in (j['v'] as Map).entries) key as String: (value as Map).cast<String, int>()};
        _sent = 0;
        unawaited(push().catchError((Object _) {}));
      case 'rows':
        final rows = [for (final r in j['r'] as List) _Incoming.read(r)];
        for (final r in rows) {
          final k = (_known ??= {})[r.table] ??= {};
          k[r.uid] = max(k[r.uid] ?? -1, r.updated);
        }
        final result = await sync._apply(rows, end: j['end'] == true);
        for (final h in result.files) {
          await _json({'t': 'want', 'f': h});
        }
        _again.addAll(result.newer);
        if (_again.isNotEmpty) unawaited(push().catchError((Object _) {}));
      case 'want':
        final hash = j['f'] as String, data = await sync._file(hash);
        if (data == null) return;
        final head = [2, for (var i = 0; i < 64; i += 2) int.parse(hash.substring(i, i + 2), radix: 16)];
        await send((BytesBuilder(copy: false)..add(head)..add(data)).takeBytes());
    }
  }

  @override
  Future<void> push() async {
    if (_known == null) return;
    if (_pushing) {
      _more = true;
      return;
    }
    _pushing = true;
    try {
      do {
        _more = false;
        final changed = await sync._changedSince(_sent);
        final todo = <({String table, String uid})>[];
        for (final r in changed.rows) {
          final k = _known![r.table] ??= {};
          final has = k[r.uid];
          if (has != null && has >= r.updated) continue;
          k[r.uid] = r.updated;
          // It never had this row. But something that waits for it must know.
          if (r.deleted && has == null && !sync._loosely.contains(r.table)) continue;
          todo.add((table: r.table, uid: r.uid));
        }
        todo.addAll(_again.where((a) => !todo.contains(a)));
        _again.clear();
        for (var i = 0; i < todo.length; i += _rows) {
          final part = await sync._export(todo.sublist(i, min(i + _rows, todo.length)));
          await _sendRows(part, end: i + _rows >= todo.length);
        }
        // The last part of an earlier exchange may be lost, and rows there still wait for it.
        if (todo.isEmpty && !_ended) await _sendRows(const [], end: true);
        _ended = true;
        _sent = changed.seq;
      } while (_more || _again.isNotEmpty);
    } finally {
      _pushing = false;
    }
  }

  Future<void> _sendRows(List<List<Object?>> rows, {required bool end}) async {
    final m = utf8.encode(jsonEncode({'t': 'rows', 'r': rows, 'end': end}));
    if (m.length > _size && rows.length > 1) {
      final half = rows.length ~/ 2;
      await _sendRows(rows.sublist(0, half), end: false);
      return _sendRows(rows.sublist(half), end: end);
    }
    await send(Uint8List.fromList([0, ...m]));
  }
}
