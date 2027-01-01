import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path_provider/path_provider.dart';

import '../core/local_sync/db_sync.dart';
import '../core/local_sync/lan_transport.dart';
import '../core/local_sync/local_sync.dart';
import 'reader_database.dart';

/// What Readora shares between a person's devices: the last page, the markup and the bookmark
/// targets of each PDF. A PDF is known by the SHA-256 of its content. The files, their names and
/// places, the library, the reading history and the settings stay on each device.
const readoraSyncTables = [
  SyncTable('shared_documents'),
  SyncTable('shared_markup'),
  SyncTable('shared_bookmarks'),
];

const readoraLanApp = LanApp(
  id: 'readora',
  name: 'Readora',
  port: 47835,
  schema: readerSchemaVersion,
);

LocalSync readoraSync(
  ReaderDatabase database, {
  void Function()? onApplied,
  Future<Directory> Function()? directory,
  bool testNetwork = false,
  bool? isPhone,
  int? port,
}) => LocalSync(
  app: readoraLanApp,
  tables: readoraSyncTables,
  db: () async => DriftSyncDb(database),
  directory:
      directory ??
      () async => Directory(
        '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}local_sync',
      ),
  onApplied: onApplied,
  testNetwork: testNetwork,
  isPhone: isPhone,
  port: port,
);

/// Lets sync use the app's own drift connection. Inside a transaction, drift sends statements
/// of this database to that transaction by itself.
class DriftSyncDb implements SyncDb {
  DriftSyncDb(this._db, [this._inside = false]);
  final ReaderDatabase _db;
  final bool _inside;

  @override
  Future<List<Row>> select(
    String sql, [
    List<Object?> args = const [],
  ]) async => [
    for (final r
        in await _db
            .customSelect(sql, variables: [for (final a in args) Variable(a)])
            .get())
      r.data,
  ];

  @override
  Future<void> execute(String sql, [List<Object?> args = const []]) =>
      _db.customStatement(sql, args);

  @override
  Future<T> transaction<T>(Future<T> Function(SyncDb tx) work) => _inside
      ? work(this)
      : _db.transaction(() => work(DriftSyncDb(_db, true)));
}
