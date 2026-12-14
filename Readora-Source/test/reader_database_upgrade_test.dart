import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readora/navigation/reading_history.dart';
import 'package:readora/storage/reader_database.dart';

/// Minimal replica of the shipped v1 schema, used only to prove that a real
/// v1 file upgrades in place without losing reading state.
class _V1Database extends GeneratedDatabase {
  _V1Database(super.executor);

  @override
  int get schemaVersion => 1;
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      await customStatement('''CREATE TABLE documents (
      id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL,
      last_opened INTEGER NOT NULL, pinned INTEGER NOT NULL DEFAULT 0 CHECK(pinned IN (0, 1)),
      page INTEGER NOT NULL DEFAULT 1 CHECK(page > 0), x REAL NOT NULL DEFAULT 0,
      y REAL NOT NULL DEFAULT 0, zoom REAL NOT NULL DEFAULT 1,
      history TEXT NOT NULL DEFAULT '{"back":[],"forward":[]}'
    )''');
      await customStatement(
        'CREATE TABLE settings (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)',
      );
      await customStatement(
        'CREATE TABLE panel_preferences (id TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)',
      );
    },
  );
}

/// Minimal replica of the shipped v2 schema, used to prove that a real v2 file
/// upgrades in place to v3 without losing documents, layout, or settings.
class _V2Database extends GeneratedDatabase {
  _V2Database(super.executor);

  @override
  int get schemaVersion => 2;
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      await customStatement('''CREATE TABLE documents (
      id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL,
      last_opened INTEGER NOT NULL, pinned INTEGER NOT NULL DEFAULT 0 CHECK(pinned IN (0, 1)),
      page INTEGER NOT NULL DEFAULT 1 CHECK(page > 0), x REAL NOT NULL DEFAULT 0,
      y REAL NOT NULL DEFAULT 0, zoom REAL NOT NULL DEFAULT 1,
      history TEXT NOT NULL DEFAULT '{"back":[],"forward":[]}',
      fit_mode TEXT NOT NULL DEFAULT 'fitWidth',
      single_page INTEGER NOT NULL DEFAULT 0 CHECK(single_page IN (0, 1)),
      missing INTEGER NOT NULL DEFAULT 0 CHECK(missing IN (0, 1))
    )''');
      await customStatement(
        'CREATE TABLE settings (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)',
      );
      await customStatement(
        'CREATE TABLE panel_preferences (id TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL)',
      );
    },
  );
}

void main() {
  test('upgrades a version 2 database to version 3 without data loss', () async {
    final root = await Directory('.dart_tool/readora-tests')
        .create(recursive: true);
    final folder = await root.createTemp('upgrade-v2-v3-');
    final file = File('${folder.path}${Platform.pathSeparator}readora.sqlite');
    try {
      final v2 = _V2Database(NativeDatabase(file));
      await v2.customStatement(
        'INSERT INTO documents(id,name,last_opened,pinned,page,x,y,zoom,history,fit_mode,single_page,missing) VALUES(?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          'content://com.android.externalstorage.documents/document/primary%3Amanual.pdf',
          'Manual.pdf',
          9999,
          1,
          18,
          12.0,
          44.0,
          1.5,
          '{"back":[{"page":1,"x":0,"y":0,"zoom":1}],"forward":[]}',
          'fitPage',
          1,
          0,
        ],
      );
      await v2.customStatement(
        "INSERT INTO settings(key,value) VALUES('glass','solid')",
      );
      await v2.close();

      final db = ReaderDatabase(NativeDatabase(file));
      const docId =
          'content://com.android.externalstorage.documents/document/primary%3Amanual.pdf';
      final restored = await db.loadState(docId);
      expect(restored, isNotNull);
      expect(restored!.destination.page, 18);
      expect(restored.destination.zoom, 1.5);
      expect(restored.fitMode, 'fitPage');
      expect(restored.singlePage, isTrue);
      expect(restored.rotation, 0);
      expect(restored.history.back, hasLength(1));
      expect(await db.setting('glass'), 'solid');

      // Save markup and mark temporarily unavailable (SAF permission revoked):
      // reading history and annotations must NOT be lost.
      await db.replaceDocumentAnnotations(docId, [
        (id: 'm1', page: 18, data: '{"id":"m1","page":18}'),
      ]);
      await db.setMissing(docId, true);
      expect((await db.loadState(docId))?.destination.page, 18);
      expect(await db.loadAnnotations(docId), ['{"id":"m1","page":18}']);

      // Relinking to a new SAF URI preserves history, rotation, and markup.
      await db.saveState(
        docId,
        restored.destination,
        restored.history,
        rotation: 2,
      );
      const relinkedId =
          'content://com.android.externalstorage.documents/document/primary%3Amanual_new.pdf';
      await db.relinkDocument(docId, relinkedId, 'Manual.pdf');
      final afterRelink = await db.loadState(relinkedId);
      expect(afterRelink?.destination.page, 18);
      expect(afterRelink?.rotation, 2);
      expect(afterRelink?.history.back, hasLength(1));
      expect(await db.loadAnnotations(relinkedId), ['{"id":"m1","page":18}']);

      // v4 bookmark_overrides table works cleanly after upgrade from v2.
      await db.upsertBookmarkOverride(
        documentId: relinkedId,
        bookmarkId: 'Chapter 1',
        page: 18,
        path: '0',
        title: 'Chapter 1',
      );
      expect(
        (await db.loadBookmarkOverrides(relinkedId))['Chapter 1']?.page,
        18,
      );

      // v5 workspace_tabs table works cleanly after upgrade from v2.
      await db.saveWorkspaceTabs([
        (documentId: relinkedId, name: 'Manual.pdf', isActive: true),
      ]);
      final tabs = await db.loadWorkspaceTabs();
      expect(tabs, hasLength(1));
      expect(tabs.single.documentId, relinkedId);
      expect(tabs.single.isActive, isTrue);

      await db.close();
    } finally {
      await folder.delete(recursive: true);
    }
  });

  test('upgrades a version 1 database without losing documents', () async {
    final root = await Directory('.dart_tool/readora-tests')
        .create(recursive: true);
    final folder = await root.createTemp('upgrade-');
    final file = File('${folder.path}${Platform.pathSeparator}readora.sqlite');
    try {
      final v1 = _V1Database(NativeDatabase(file));
      await v1.customStatement(
        "INSERT INTO documents(id,name,last_opened,pinned,page,x,y,zoom,history) VALUES(?,?,?,?,?,?,?,?,?)",
        [
          'file:///book.pdf',
          'Book',
          1234,
          1,
          42,
          3.5,
          17.0,
          1.75,
          '{"back":[],"forward":[]}',
        ],
      );
      await v1.customStatement(
        "INSERT INTO settings(key,value) VALUES('theme','dark')",
      );
      await v1.customStatement(
        "INSERT INTO panel_preferences(id,value) VALUES('outline','{\"dock\":\"right\"}')",
      );
      await v1.close();

      final db = ReaderDatabase(NativeDatabase(file));
      final restored = await db.loadState('file:///book.pdf');
      expect(restored, isNotNull);
      expect(restored!.destination.page, 42);
      expect(restored.destination.x, 3.5);
      expect(restored.destination.y, 17.0);
      expect(restored.destination.zoom, 1.75);
      expect(restored.fitMode, 'fitWidth');
      expect(restored.singlePage, isFalse);
      expect(await db.setting('theme'), 'dark');
      expect(await db.panelPreference('outline'), '{"dock":"right"}');
      expect((await db.recentDocuments()).single['pinned'], 1);
      expect((await db.recentDocuments()).single['missing'], 0);

      await db.saveState(
        'file:///book.pdf',
        const ReadingDestination(page: 43, x: 0, y: 0, zoom: 1),
        ReadingHistory(),
        fitMode: 'fitPage',
        singlePage: true,
        rotation: 3,
      );
      final updated = await db.loadState('file:///book.pdf');
      expect(updated?.fitMode, 'fitPage');
      expect(updated?.singlePage, isTrue);
      expect(updated?.rotation, 3);

      // v3 annotations table persists and survives relink.
      await db.replaceDocumentAnnotations('file:///book.pdf', [
        (id: 'a1', page: 43, data: '{"id":"a1","page":43}'),
      ]);
      expect(await db.loadAnnotations('file:///book.pdf'), [
        '{"id":"a1","page":43}',
      ]);
      await db.relinkDocument('file:///book.pdf', 'file:///moved.pdf', 'Moved');
      expect(await db.loadAnnotations('file:///moved.pdf'), [
        '{"id":"a1","page":43}',
      ]);
      expect((await db.loadState('file:///moved.pdf'))?.rotation, 3);

      await db.setMissing('file:///moved.pdf', true);
      expect((await db.recentDocuments()).single['missing'], 1);
      await db.close();
    } finally {
      await folder.delete(recursive: true);
    }
  });
}
