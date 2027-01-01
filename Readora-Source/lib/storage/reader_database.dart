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

const int readerSchemaVersion = 6;

/// Schema history:
/// * v1 — documents, settings, panel_preferences.
/// * v2 — documents.fit_mode, documents.single_page, documents.missing.
/// * v3 — documents.rotation, annotations table.
/// * v4 — bookmark_overrides table for instant, persistent destination updates.
/// * v5 — workspace_tabs table for multi-document Tab Mode restoration & recovery.
/// * v6: documents.digest, and shared_documents, shared_markup, shared_bookmarks. They belong
///   to the content of a PDF instead of its place, so that local sync can share them.
///
/// Migrations only ever add columns or tables; user documents, history and
/// settings are never dropped. Bump [schemaVersion] and extend [migration] for
/// every change.
class ReaderDatabase extends GeneratedDatabase {
  ReaderDatabase(super.executor);

  /// The page and the markup of each open document as this window last read or wrote them.
  /// Only differences from them are written to the shared tables, because another device or
  /// window can have changed the rest.
  final _pages = <String, int>{};
  final _markup = <String, Map<String, String>>{};

  @override
  int get schemaVersion => readerSchemaVersion;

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
      digest TEXT
    )''');
      await _createIndexes();
      await _createSettings();
      await _createAnnotations();
      await _createBookmarkOverrides();
      await _createWorkspaceTabs();
      await _createShared();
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
        if (!await _hasColumn('documents', 'digest')) {
          await customStatement('ALTER TABLE documents ADD COLUMN digest TEXT');
        }
        await _createShared();
      }
    },
  );

  /// Ids are `digest:id`.
  Future<void> _createShared() async {
    await customStatement('''CREATE TABLE IF NOT EXISTS shared_documents (
      digest TEXT PRIMARY KEY NOT NULL,
      page INTEGER NOT NULL DEFAULT 1 CHECK(page > 0)
    )''');
    await customStatement('''CREATE TABLE IF NOT EXISTS shared_markup (
      id TEXT PRIMARY KEY NOT NULL,
      digest TEXT NOT NULL,
      page INTEGER NOT NULL,
      data TEXT NOT NULL,
      updated_at INTEGER NOT NULL
    )''');
    await customStatement('''CREATE TABLE IF NOT EXISTS shared_bookmarks (
      id TEXT PRIMARY KEY NOT NULL,
      digest TEXT NOT NULL,
      bookmark_id TEXT NOT NULL,
      page INTEGER NOT NULL CHECK(page > 0),
      path TEXT NOT NULL,
      title TEXT NOT NULL,
      updated_at INTEGER NOT NULL
    )''');
    for (final table in ['shared_markup', 'shared_bookmarks']) {
      await customStatement(
        'CREATE INDEX IF NOT EXISTS ${table}_digest ON $table(digest)',
      );
    }
  }

  Future<String?> _digestOf(String id) async {
    final rows = await customSelect(
      'SELECT digest FROM documents WHERE id=?',
      variables: [Variable.withString(id)],
    ).get();
    return rows.isEmpty ? null : rows.single.read<String?>('digest');
  }

  /// Ties the document at [id] to its content, whose SHA-256 is [digest], and takes over the
  /// last page and the bookmark targets that another device has for the same content. Call it
  /// before [loadState], and after the app saved the PDF.
  Future<void> shareDocument(String id, String digest) => transaction(() async {
    final rows = await customSelect(
      'SELECT page,digest FROM documents WHERE id=?',
      variables: [Variable.withString(id)],
    ).get();
    if (rows.isEmpty) return;
    final old = rows.single.read<String?>('digest');
    var page = rows.single.read<int>('page');
    final shared = await customSelect(
      'SELECT page FROM shared_documents WHERE digest=?',
      variables: [Variable.withString(digest)],
    ).get();
    if (shared.isEmpty) {
      await customStatement(
        'INSERT INTO shared_documents(digest,page) VALUES(?,?)',
        [digest, page],
      );
    } else {
      final there = shared.single.read<int>('page');
      if (old != digest && page > there) {
        await customStatement(
          'UPDATE shared_documents SET page=? WHERE digest=?',
          [page, digest],
        );
      } else {
        page = there;
      }
    }
    if (old != digest) {
      await customStatement(
        "INSERT OR IGNORE INTO shared_markup(id,digest,page,data,updated_at) SELECT ?||':'||id,?,page,data,updated_at FROM annotations WHERE document_id=?",
        [digest, digest, id],
      );
      await customStatement('DELETE FROM annotations WHERE document_id=?', [
        id,
      ]);
      if (old != null) {
        // The PDF was changed. Another device can still have the old one.
        await customStatement(
          'INSERT OR IGNORE INTO shared_markup(id,digest,page,data,updated_at) SELECT ?||substr(id,?),?,page,data,updated_at FROM shared_markup WHERE digest=?',
          [digest, old.length + 1, digest, old],
        );
      }
      await customStatement(
        "INSERT OR IGNORE INTO shared_bookmarks(id,digest,bookmark_id,page,path,title,updated_at) SELECT ?||':'||bookmark_id,?,bookmark_id,page,path,title,updated_at FROM bookmark_overrides WHERE document_id=?",
        [digest, digest, id],
      );
      await customStatement('UPDATE documents SET digest=? WHERE id=?', [
        digest,
        id,
      ]);
    }
    await customStatement(
      'INSERT INTO bookmark_overrides(document_id,bookmark_id,page,path,title,updated_at) SELECT ?,bookmark_id,page,path,title,updated_at FROM shared_bookmarks WHERE digest=? ON CONFLICT(document_id,bookmark_id) DO UPDATE SET page=excluded.page,path=excluded.path,title=excluded.title,updated_at=excluded.updated_at',
      [id, digest],
    );
    await customStatement(
      'UPDATE documents SET page=?,x=0,y=0 WHERE id=? AND page<>?',
      [page, id, page],
    );
    _pages[id] = page;
  });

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
  }) async {
    await customStatement(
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
    // Only when this window turned the page. It can be open at an old page while the person
    // reads on with another device.
    final page = _pages[id];
    if (page == null || page == destination.page) return;
    await customStatement(
      'INSERT INTO shared_documents(digest,page) SELECT digest,? FROM documents WHERE id=? AND digest IS NOT NULL ON CONFLICT(digest) DO UPDATE SET page=excluded.page',
      [destination.page, id],
    );
    _pages[id] = destination.page;
  }

  Future<List<Map<String, Object?>>> recentDocuments() async {
    final rows = await customSelect(
      'SELECT id,name,last_opened,pinned,page,missing FROM documents ORDER BY pinned DESC,last_opened DESC',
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
      'SELECT page,x,y,zoom,history,last_opened,pinned,fit_mode,single_page,rotation,digest FROM documents WHERE id=?',
      variables: [Variable.withString(oldId)],
    ).get();
    if (rows.isEmpty) return;
    final row = rows.single;
    await transaction(() async {
      await customStatement(
        'INSERT OR REPLACE INTO documents(id,name,last_opened,pinned,page,x,y,zoom,history,fit_mode,single_page,missing,rotation,digest) VALUES(?,?,?,?,?,?,?,?,?,?,?,0,?,?)',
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
          row.read<String?>('digest'),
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
        await customStatement('DELETE FROM documents WHERE id=?', [oldId]);
      }
    });
  }

  Future<void> setMissing(String id, bool missing) => customStatement(
    'UPDATE documents SET missing=? WHERE id=?',
    [missing ? 1 : 0, id],
  );

  Future<String?> setting(String key) async {
    final rows = await customSelect(
      'SELECT value FROM settings WHERE key=?',
      variables: [Variable.withString(key)],
    ).get();
    return rows.isEmpty ? null : rows.single.read<String>('value');
  }

  Future<void> setSetting(String key, String value) => customStatement(
    'INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value',
    [key, value],
  );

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

  /// With [keepShared], what belongs to the content stays, because deleting it here would delete
  /// it on the connected devices too.
  Future<void> removeDocument(String id, {bool keepShared = false}) async {
    await transaction(() async {
      final digest = keepShared ? null : await _digestOf(id);
      if (digest != null) {
        final others = await customSelect(
          'SELECT 1 FROM documents WHERE digest=? AND id<>?',
          variables: [Variable.withString(digest), Variable.withString(id)],
        ).get();
        if (others.isEmpty) {
          for (final table in [
            'shared_markup',
            'shared_bookmarks',
            'shared_documents',
          ]) {
            await customStatement('DELETE FROM $table WHERE digest=?', [
              digest,
            ]);
          }
        }
      }
      await customStatement('DELETE FROM annotations WHERE document_id=?', [
        id,
      ]);
      await customStatement(
        'DELETE FROM bookmark_overrides WHERE document_id=?',
        [id],
      );
      await customStatement('DELETE FROM documents WHERE id=?', [id]);
    });
  }

  Future<void> setPinned(String id, bool pinned) => customStatement(
    'UPDATE documents SET pinned=? WHERE id=?',
    [pinned ? 1 : 0, id],
  );

  /// Loads all raw JSON annotation payloads stored for [documentId].
  Future<List<String>> loadAnnotations(String documentId) async {
    final digest = await _digestOf(documentId);
    if (digest != null) {
      final rows = await customSelect(
        'SELECT id,data FROM shared_markup WHERE digest=? ORDER BY page ASC, updated_at ASC, id ASC',
        variables: [Variable.withString(digest)],
      ).get();
      _markup[documentId] = {
        for (final row in rows)
          row.read<String>('id').substring(digest.length + 1): row.read<String>(
            'data',
          ),
      };
      return rows.map((row) => row.read<String>('data')).toList();
    }
    final rows = await customSelect(
      'SELECT data FROM annotations WHERE document_id=? ORDER BY page ASC, updated_at ASC',
      variables: [Variable.withString(documentId)],
    ).get();
    return rows.map((row) => row.read<String>('data')).toList();
  }

  /// Replaces all persisted markup shapes for [documentId] inside one
  /// transaction so partial writes cannot occur on unexpected exit. Shapes that came from
  /// another device or window since [loadAnnotations] stay.
  Future<void> replaceDocumentAnnotations(
    String documentId,
    List<({String id, int page, String data})> items,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      final digest = await _digestOf(documentId);
      if (digest != null) {
        final before = _markup[documentId] ?? const <String, String>{};
        final after = {for (final item in items) item.id: item.data};
        for (final id in before.keys.where((id) => !after.containsKey(id))) {
          await customStatement('DELETE FROM shared_markup WHERE id=?', [
            '$digest:$id',
          ]);
        }
        for (final item in items.where((i) => before[i.id] != i.data)) {
          await customStatement(
            'INSERT INTO shared_markup(id,digest,page,data,updated_at) VALUES(?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET page=excluded.page,data=excluded.data,updated_at=excluded.updated_at',
            ['$digest:${item.id}', digest, item.page, item.data, now],
          );
        }
        _markup[documentId] = after;
        return;
      }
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
  }) => transaction(() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await customStatement(
      'INSERT INTO bookmark_overrides(document_id,bookmark_id,page,path,title,updated_at) VALUES(?,?,?,?,?,?) ON CONFLICT(document_id,bookmark_id) DO UPDATE SET page=excluded.page,path=excluded.path,title=excluded.title,updated_at=excluded.updated_at',
      [documentId, bookmarkId, page, path, title, now],
    );
    await customStatement(
      "INSERT INTO shared_bookmarks(id,digest,bookmark_id,page,path,title,updated_at) SELECT digest||':'||?,digest,?,?,?,?,? FROM documents WHERE id=? AND digest IS NOT NULL ON CONFLICT(id) DO UPDATE SET page=excluded.page,path=excluded.path,title=excluded.title,updated_at=excluded.updated_at",
      [bookmarkId, bookmarkId, page, path, title, now, documentId],
    );
  });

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
