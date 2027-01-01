import 'dart:convert';

import 'package:drift/drift.dart';

import '../navigation/reading_history.dart';

class StoredReaderState {
  const StoredReaderState({
    required this.destination,
    required this.history,
    this.fitMode = 'fitWidth',
    this.singlePage = false,
    this.rotation = 0,
  });
  final ReadingDestination destination;
  final ReadingHistory history;
  final String fitMode;
  final bool singlePage;

  /// Display rotation in clockwise quarter turns (0, 1, 2, 3).
  final int rotation;
}

/// Schema history:
/// * v1 — documents, settings, panel_preferences.
/// * v2 — documents.fit_mode, documents.single_page, documents.missing.
/// * v3 — documents.rotation, annotations table.
/// * v4 — bookmark_overrides table for instant, persistent destination updates.
/// * v5 — workspace_tabs table for multi-document Tab Mode restoration & recovery.
/// * v6 — documents.page_count, documents.size, documents.content for the library.
///
/// Migrations only ever add columns or tables; user documents, history and
/// settings are never dropped. Bump [schemaVersion] and extend [migration] for
/// every change.
class ReaderDatabase extends GeneratedDatabase {
  ReaderDatabase(super.executor);

  @override
  int get schemaVersion => 6;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (_) async {
      // WAL mode + busy timeout allows concurrent native Windows Readora
      // windows to share the SQLite database safely without lock failures.
      try {
        await customStatement('PRAGMA journal_mode=WAL');
        await customStatement('PRAGMA busy_timeout=5000');
      } catch (_) {
        // In-memory test databases ignore WAL mode safely.
      }
    },
    onCreate: (_) async {
      await customStatement('''CREATE TABLE documents (
      id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL,
      last_opened INTEGER NOT NULL, pinned INTEGER NOT NULL DEFAULT 0 CHECK(pinned IN (0, 1)),
      page INTEGER NOT NULL DEFAULT 1 CHECK(page > 0), x REAL NOT NULL DEFAULT 0,
      y REAL NOT NULL DEFAULT 0, zoom REAL NOT NULL DEFAULT 1,
      history TEXT NOT NULL DEFAULT '{"back":[],"forward":[]}',
      fit_mode TEXT NOT NULL DEFAULT 'fitWidth',
      single_page INTEGER NOT NULL DEFAULT 0 CHECK(single_page IN (0, 1)),
      missing INTEGER NOT NULL DEFAULT 0 CHECK(missing IN (0, 1)),
      rotation INTEGER NOT NULL DEFAULT 0,
      page_count INTEGER NOT NULL DEFAULT 0, size INTEGER NOT NULL DEFAULT 0,
      content TEXT NOT NULL DEFAULT ''
    )''');
      await _createIndexes();
      await _createSettings();
      await _createAnnotations();
      await _createBookmarkOverrides();
      await _createWorkspaceTabs();
    },
    onUpgrade: (migrator, from, to) async {
      if (from < 2) {
        if (!await _hasColumn('documents', 'fit_mode')) {
          await customStatement(
            "ALTER TABLE documents ADD COLUMN fit_mode TEXT NOT NULL DEFAULT 'fitWidth'",
          );
        }
        if (!await _hasColumn('documents', 'single_page')) {
          await customStatement(
            'ALTER TABLE documents ADD COLUMN single_page INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (!await _hasColumn('documents', 'missing')) {
          await customStatement(
            'ALTER TABLE documents ADD COLUMN missing INTEGER NOT NULL DEFAULT 0',
          );
        }
        await _createIndexes();
        await _createSettings();
      }
      if (from < 3) {
        if (!await _hasColumn('documents', 'rotation')) {
          await customStatement(
            'ALTER TABLE documents ADD COLUMN rotation INTEGER NOT NULL DEFAULT 0',
          );
        }
        await _createAnnotations();
      }
      if (from < 4) {
        await _createBookmarkOverrides();
      }
      if (from < 5) {
        await _createWorkspaceTabs();
      }
      if (from < 6) {
        for (final column in const [
          'page_count INTEGER NOT NULL DEFAULT 0',
          'size INTEGER NOT NULL DEFAULT 0',
          "content TEXT NOT NULL DEFAULT ''",
        ]) {
          if (!await _hasColumn('documents', column.split(' ').first)) {
            await customStatement('ALTER TABLE documents ADD COLUMN $column');
          }
        }
      }
    },
  );

  Future<void> _createIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS documents_recent ON documents(last_opened DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS documents_pinned_recent ON documents(pinned DESC, last_opened DESC)',
    );
  }

  Future<void> _createSettings() async {
    await customStatement(
      'CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)',
    );
    await customStatement(
      'CREATE TABLE IF NOT EXISTS panel_preferences (id TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)',
    );
  }

  Future<void> _createAnnotations() async {
    await customStatement('''CREATE TABLE IF NOT EXISTS annotations (
      id TEXT PRIMARY KEY NOT NULL,
      document_id TEXT NOT NULL,
      page INTEGER NOT NULL,
      data TEXT NOT NULL,
      updated_at INTEGER NOT NULL
    )''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS annotations_doc_page ON annotations(document_id, page)',
    );
  }

  Future<void> _createBookmarkOverrides() async {
    await customStatement('''CREATE TABLE IF NOT EXISTS bookmark_overrides (
      document_id TEXT NOT NULL,
      bookmark_id TEXT NOT NULL,
      page INTEGER NOT NULL CHECK(page > 0),
      path TEXT NOT NULL,
      title TEXT NOT NULL,
      updated_at INTEGER NOT NULL,
      PRIMARY KEY (document_id, bookmark_id)
    )''');
    await customStatement(
      'CREATE INDEX IF NOT EXISTS bookmark_overrides_doc ON bookmark_overrides(document_id)',
    );
  }

  Future<void> _createWorkspaceTabs() async {
    await customStatement('''CREATE TABLE IF NOT EXISTS workspace_tabs (
      tab_order INTEGER PRIMARY KEY NOT NULL,
      document_id TEXT NOT NULL,
      name TEXT NOT NULL,
      is_active INTEGER NOT NULL DEFAULT 0 CHECK(is_active IN (0, 1)),
      updated_at INTEGER NOT NULL
    )''');
  }

  Future<bool> _hasColumn(String table, String column) async {
    final rows = await customSelect('PRAGMA table_info($table)').get();
    return rows.any((row) => row.read<String>('name') == column);
  }

  Future<void> ensureDocument(String id, String name) => customStatement(
    'INSERT INTO documents(id,name,last_opened) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET name=excluded.name,last_opened=excluded.last_opened',
    [id, name, DateTime.now().millisecondsSinceEpoch],
  );

  Future<StoredReaderState?> loadState(String id) async {
    final rows = await customSelect(
      'SELECT page,x,y,zoom,history,fit_mode,single_page,rotation FROM documents WHERE id=?',
      variables: [Variable.withString(id)],
    ).get();
    if (rows.isEmpty) return null;
    final row = rows.single;
    return StoredReaderState(
      destination: ReadingDestination(
        page: row.read<int>('page'),
        x: row.read<double>('x'),
        y: row.read<double>('y'),
        zoom: row.read<double>('zoom'),
      ),
      history: ReadingHistory.decode(row.read<String>('history')),
      fitMode: row.read<String>('fit_mode'),
      singlePage: row.read<int>('single_page') == 1,
      rotation: ((row.read<int>('rotation') % 4) + 4) % 4,
    );
  }

  Future<void> saveState(
    String id,
    ReadingDestination destination,
    ReadingHistory history, {
    String? fitMode,
    bool? singlePage,
    int? rotation,
  }) => customStatement(
    'UPDATE documents SET page=?,x=?,y=?,zoom=?,history=?,fit_mode=COALESCE(?,fit_mode),single_page=COALESCE(?,single_page),rotation=COALESCE(?,rotation) WHERE id=?',
    [
      destination.page,
      destination.x,
      destination.y,
      destination.zoom,
      history.encode(),
      fitMode,
      singlePage == null ? null : (singlePage ? 1 : 0),
      rotation == null ? null : ((rotation % 4) + 4) % 4,
      id,
    ],
  );

  /// Remembers what the library shows, and by what a moved PDF is known again.
  Future<void> rememberContent(
    String id, {
    required int pages,
    required int size,
    required String content,
  }) => customStatement(
    'UPDATE documents SET page_count=?,size=?,content=? WHERE id=?',
    [pages, size, content, id],
  );

  /// Keeps how much of a book was read, in percent.
  Future<void> savePercent(String id, int percent) => customStatement(
    'UPDATE documents SET page=?,page_count=100 WHERE id=?',
    [percent.clamp(1, 100), id],
  );

  Future<bool> knows(String id) async => (await customSelect(
    'SELECT 1 FROM documents WHERE id=?',
    variables: [Variable.withString(id)],
  ).get()).isNotEmpty;

  /// Other documents that had this content when they were last open.
  Future<List<String>> withContent(String content) async => [
    for (final row in await customSelect(
      "SELECT id FROM documents WHERE content=? AND content<>'' ORDER BY last_opened DESC",
      variables: [Variable.withString(content)],
    ).get())
      row.read<String>('id'),
  ];

  Future<List<Map<String, Object?>>> recentDocuments() async {
    final rows = await customSelect(
      'SELECT id,name,last_opened,pinned,page,missing,page_count,size FROM documents ORDER BY pinned DESC,last_opened DESC',
    ).get();
    return rows.map((row) => row.data).toList();
  }

  Future<List<Map<String, Object?>>> searchDocuments(String query) async {
    final rows = await customSelect(
      'SELECT id,name,last_opened,pinned,page,missing FROM documents WHERE name LIKE ? ORDER BY pinned DESC,last_opened DESC',
      variables: [Variable.withString('%$query%')],
    ).get();
    return rows.map((row) => row.data).toList();
  }

  /// Moves a document record to a new URI without discarding history or markup.
  Future<void> relinkDocument(String oldId, String newId, String name) async {
    final rows = await customSelect(
      'SELECT page,x,y,zoom,history,last_opened,pinned,fit_mode,single_page,rotation,page_count,size,content FROM documents WHERE id=?',
      variables: [Variable.withString(oldId)],
    ).get();
    if (rows.isEmpty) return;
    final row = rows.single;
    await transaction(() async {
      await customStatement(
        'INSERT OR REPLACE INTO documents(id,name,last_opened,pinned,page,x,y,zoom,history,fit_mode,single_page,missing,rotation,page_count,size,content) VALUES(?,?,?,?,?,?,?,?,?,?,?,0,?,?,?,?)',
        [
          newId,
          name,
          row.read<int>('last_opened'),
          row.read<int>('pinned'),
          row.read<int>('page'),
          row.read<double>('x'),
          row.read<double>('y'),
          row.read<double>('zoom'),
          row.read<String>('history'),
          row.read<String>('fit_mode'),
          row.read<int>('single_page'),
          row.read<int>('rotation'),
          row.read<int>('page_count'),
          row.read<int>('size'),
          row.read<String>('content'),
        ],
      );
      if (oldId != newId) {
        await customStatement(
          'UPDATE annotations SET document_id=? WHERE document_id=?',
          [newId, oldId],
        );
        await customStatement(
          'UPDATE bookmark_overrides SET document_id=? WHERE document_id=?',
          [newId, oldId],
        );
        await customStatement(
          'UPDATE OR REPLACE settings SET key=? WHERE key=?',
          ['view:$newId', 'view:$oldId'],
        );
        await customStatement(
          'UPDATE OR REPLACE settings SET key=? WHERE key=?',
          ['work:$newId', 'work:$oldId'],
        );
        await customStatement('DELETE FROM documents WHERE id=?', [oldId]);
      }
    });
  }

  Future<void> setMissing(String id, bool missing) => customStatement(
    'UPDATE documents SET missing=? WHERE id=?',
    [missing ? 1 : 0, id],
  );

  /// The settings of the app, read in one step at the first use.
  Future<Map<String, String>>? _settings;

  /// Settings that belong to one document are read when it opens.
  static bool _isOwn(String key) =>
      key.startsWith('view:') || key.startsWith('work:');

  Future<Map<String, String>> _readSettings() async => {
    for (final row in await customSelect(
      "SELECT key,value FROM settings WHERE key NOT LIKE 'view:%' AND key NOT LIKE 'work:%'",
    ).get())
      row.read<String>('key'): row.read<String>('value'),
  };

  Future<String?> setting(String key) async {
    if (!_isOwn(key)) {
      try {
        return (await (_settings ??= _readSettings()))[key];
      } catch (_) {
        _settings = null;
        rethrow;
      }
    }
    final rows = await customSelect(
      'SELECT value FROM settings WHERE key=?',
      variables: [Variable.withString(key)],
    ).get();
    return rows.isEmpty ? null : rows.single.read<String>('value');
  }

  Future<void> setSetting(String key, String value) async {
    if (!_isOwn(key)) {
      final known = await (_settings ?? Future.value(<String, String>{}));
      known[key] = value;
    }
    await customStatement(
      'INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value',
      [key, value],
    );
  }

  Future<void> removeSetting(String key) async {
    (await (_settings ?? Future.value(<String, String>{}))).remove(key);
    await customStatement('DELETE FROM settings WHERE key=?', [key]);
  }

  /// All settings of the app, for a backup.
  Future<Map<String, String>> allSettings() => _readSettings();

  Future<String?> panelPreference(String id) async {
    final rows = await customSelect(
      'SELECT value FROM panel_preferences WHERE id=?',
      variables: [Variable.withString(id)],
    ).get();
    return rows.isEmpty ? null : rows.single.read<String>('value');
  }

  Future<void> setPanelPreference(String id, String value) => customStatement(
    'INSERT INTO panel_preferences(id,value) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET value=excluded.value',
    [id, value],
  );

  Future<void> removeDocument(String id) async {
    await transaction(() async {
      await customStatement('DELETE FROM annotations WHERE document_id=?', [
        id,
      ]);
      await customStatement(
        'DELETE FROM bookmark_overrides WHERE document_id=?',
        [id],
      );
      await customStatement('DELETE FROM settings WHERE key IN (?,?)', [
        'view:$id',
        'work:$id',
      ]);
      await customStatement('DELETE FROM documents WHERE id=?', [id]);
    });
  }

  static const _tables = {
    'documents': 'id',
    'annotations': 'document_id',
    'bookmark_overrides': 'document_id',
  };

  Future<List<Map<String, Object?>>> _rows(
    String from, [
    List<Object?> values = const [],
  ]) async => [
    for (final row in await customSelect(
      'SELECT * FROM $from',
      variables: [for (final value in values) Variable(value)],
    ).get())
      row.data,
  ];

  /// Puts rows into [table]. What isn't a column of it is left out.
  Future<void> _insert(String table, Iterable<Object?> rows) async {
    final columns = {
      for (final row in await customSelect('PRAGMA table_info($table)').get())
        row.read<String>('name'),
    };
    for (final row in rows) {
      if (row is! Map) throw const FormatException('Not a row.');
      final names = columns.where(row.containsKey).toList();
      if (names.isEmpty) continue;
      await customStatement(
        'INSERT OR REPLACE INTO $table(${names.join(',')}) VALUES(${names.map((_) => '?').join(',')})',
        [
          for (final name in names)
            switch (row[name]) {
              final String value => value,
              final num value => value,
              null => null,
              _ => throw const FormatException('Not a value.'),
            },
        ],
      );
    }
  }

  /// Removes a document and returns all that was known about it, for [putBack].
  Future<Map<String, List<Map<String, Object?>>>> takeOut(String id) async {
    final kept = {
      for (final MapEntry(:key, :value) in _tables.entries)
        key: await _rows('$key WHERE $value=?', [id]),
      'settings': await _rows('settings WHERE key IN (?,?)', [
        'view:$id',
        'work:$id',
      ]),
    };
    await removeDocument(id);
    return kept;
  }

  Future<void> putBack(Map<String, List<Map<String, Object?>>> kept) =>
      transaction(() async {
        for (final MapEntry(:key, :value) in kept.entries) {
          await _insert(key, value);
        }
      });

  /// The lock belongs to this device, and unsaved work to the file as it is now.
  static bool _staysHere(Object? key) =>
      '$key'.startsWith('app_lock') || '$key'.startsWith('work:');

  /// Settings, reading places, bubbles and drawings, as text that [restoreBackup] reads.
  Future<String> backup() async => jsonEncode({
    'readora_backup': 1,
    for (final table in _tables.keys) table: await _rows(table),
    'panel_preferences': await _rows('panel_preferences'),
    'settings': [
      for (final row in await _rows('settings'))
        if (!_staysHere(row['key'])) row,
    ],
  });

  /// Takes what [backup] wrote. Places that are newer here stay. Returns the number of PDFs.
  Future<int> restoreBackup(String text) async {
    final all = jsonDecode(text);
    if (all is! Map || all['readora_backup'] != 1) {
      throw const FormatException('This is not a backup of Readora.');
    }
    List<Object?> list(String name) =>
        all[name] is List ? all[name] as List : const [];
    final here = {
      for (final row in await _rows('documents')) row['id']: row['last_opened'],
    };
    final documents = [
      for (final row in list('documents'))
        if (row is Map && row['id'] is String && row['last_opened'] is int)
          if (((here[row['id']] as int?) ?? -1) < (row['last_opened'] as int))
            row,
    ];
    final ids = {for (final row in documents) row['id']};
    await transaction(() async {
      await _insert('documents', documents);
      for (final table in ['annotations', 'bookmark_overrides']) {
        for (final id in ids) {
          await customStatement('DELETE FROM $table WHERE document_id=?', [id]);
        }
        await _insert(
          table,
          list(table)
              .where((row) => row is Map && ids.contains(row['document_id'])),
        );
      }
      await _insert('panel_preferences', list('panel_preferences'));
      await _insert(
        'settings',
        list('settings').where((row) => row is Map && !_staysHere(row['key'])),
      );
    });
    _settings = null;
    return documents.length;
  }

  Future<void> setPinned(String id, bool pinned) => customStatement(
    'UPDATE documents SET pinned=? WHERE id=?',
    [pinned ? 1 : 0, id],
  );

  /// Loads all raw JSON annotation payloads stored for [documentId].
  Future<List<String>> loadAnnotations(String documentId) async {
    final rows = await customSelect(
      'SELECT data FROM annotations WHERE document_id=? ORDER BY page ASC, updated_at ASC',
      variables: [Variable.withString(documentId)],
    ).get();
    return rows.map((row) => row.read<String>('data')).toList();
  }

  /// Replaces all persisted markup shapes for [documentId] inside one
  /// transaction so partial writes cannot occur on unexpected exit.
  Future<void> replaceDocumentAnnotations(
    String documentId,
    List<({String id, int page, String data})> items,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      await customStatement('DELETE FROM annotations WHERE document_id=?', [
        documentId,
      ]);
      for (final item in items) {
        await customStatement(
          'INSERT INTO annotations(id,document_id,page,data,updated_at) VALUES(?,?,?,?,?)',
          [item.id, documentId, item.page, item.data, now],
        );
      }
    });
  }

  /// Loads all persisted bookmark destination overrides for [documentId].
  Future<Map<String, ({int page, String path, String title})>>
  loadBookmarkOverrides(String documentId) async {
    final rows = await customSelect(
      'SELECT bookmark_id,page,path,title FROM bookmark_overrides WHERE document_id=?',
      variables: [Variable.withString(documentId)],
    ).get();
    return {
      for (final row in rows)
        row.read<String>('bookmark_id'): (
          page: row.read<int>('page'),
          path: row.read<String>('path'),
          title: row.read<String>('title'),
        ),
    };
  }

  /// Atomically inserts or updates a single bookmark destination override.
  Future<void> upsertBookmarkOverride({
    required String documentId,
    required String bookmarkId,
    required int page,
    required String path,
    required String title,
  }) => customStatement(
    'INSERT INTO bookmark_overrides(document_id,bookmark_id,page,path,title,updated_at) VALUES(?,?,?,?,?,?) ON CONFLICT(document_id,bookmark_id) DO UPDATE SET page=excluded.page,path=excluded.path,title=excluded.title,updated_at=excluded.updated_at',
    [
      documentId,
      bookmarkId,
      page,
      path,
      title,
      DateTime.now().millisecondsSinceEpoch,
    ],
  );

  /// Clears bookmark destination overrides after they have been embedded into a
  /// saved PDF file.
  Future<void> clearBookmarkOverrides(String documentId) => customStatement(
    'DELETE FROM bookmark_overrides WHERE document_id=?',
    [documentId],
  );

  /// Persists the ordered list of open Tab Mode documents and active tab.
  Future<void> saveWorkspaceTabs(
    List<({String documentId, String name, bool isActive})> tabs,
  ) => transaction(() async {
    await customStatement('DELETE FROM workspace_tabs');
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < tabs.length; i++) {
      await customStatement(
        'INSERT INTO workspace_tabs(tab_order,document_id,name,is_active,updated_at) VALUES(?,?,?,?,?)',
        [i, tabs[i].documentId, tabs[i].name, tabs[i].isActive ? 1 : 0, now],
      );
    }
  });

  /// Loads previously saved Tab Mode documents in their persisted order.
  Future<List<({String documentId, String name, bool isActive})>>
  loadWorkspaceTabs() async {
    final rows = await customSelect(
      'SELECT document_id, name, is_active FROM workspace_tabs ORDER BY tab_order ASC',
    ).get();
    return [
      for (final row in rows)
        (
          documentId: row.data['document_id'] as String,
          name: row.data['name'] as String,
          isActive: (row.data['is_active'] as int? ?? 0) == 1,
        ),
    ];
  }
}
