import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readora/navigation/reading_history.dart';
import 'package:readora/storage/reader_database.dart';

void main() {
  test('persists per-document history across database reopen', () async {
    final root = await Directory('.dart_tool/readora-tests')
        .create(recursive: true);
    final folder = await root.createTemp('db-');
    final file = File('${folder.path}${Platform.pathSeparator}readora.sqlite');
    try {
      var db = ReaderDatabase(NativeDatabase(file));
      await db.ensureDocument('one', 'One');
      await db.ensureDocument('two', 'Two');
      final destination = ReadingDestination(page: 20, x: 3, y: 45, zoom: 1.5);
      final history = ReadingHistory()
        ..record(const ReadingDestination(page: 10, x: 4, y: 12, zoom: 1.25))
        ..record(const ReadingDestination(page: 15, x: 8, y: 29, zoom: 1.75));
      final back = history.goBack(destination);
      expect(back?.page, 15);
      await db.saveState('one', back!, history);
      await db.setPinned('one', true);
      await db.close();
      db = ReaderDatabase(NativeDatabase(file));
      final restored = await db.loadState('one');
      expect(restored?.destination.page, 15);
      expect(restored?.destination.x, 8);
      expect(restored?.destination.y, 29);
      expect(restored?.destination.zoom, 1.75);
      expect(restored?.history.back.single.page, 10);
      expect(restored?.history.forward.single.page, 20);
      final forward = restored!.history.goForward(restored.destination);
      expect(forward?.page, 20);
      restored.history.record(forward!);
      expect(restored.history.forward, isEmpty);
      expect((await db.loadState('two'))?.destination.page, 1);
      expect((await db.recentDocuments()).first['id'], 'one');
      await db.removeDocument('one');
      expect(await db.loadState('one'), isNull);
      expect(await db.loadState('two'), isNotNull);
      await db.close();
    } finally {
      await folder.delete(recursive: true);
    }
  });

  test('searches, relinks and flags missing files without data loss', () async {
    final root = await Directory('.dart_tool/readora-tests')
        .create(recursive: true);
    final folder = await root.createTemp('library-');
    final file = File('${folder.path}${Platform.pathSeparator}readora.sqlite');
    try {
      final db = ReaderDatabase(NativeDatabase(file));
      await db.ensureDocument('file:///a/Alpha.pdf', 'Alpha Book');
      await db.ensureDocument('file:///a/beta.pdf', 'Beta Notes');
      await db.setPinned('file:///a/beta.pdf', true);
      expect((await db.recentDocuments()).first['id'], 'file:///a/beta.pdf');
      expect((await db.searchDocuments('alpha')).single['name'], 'Alpha Book');
      expect(await db.searchDocuments('missing'), isEmpty);

      final destination = const ReadingDestination(
        page: 12,
        x: 1,
        y: 2,
        zoom: 1.25,
      );
      final history = ReadingHistory()
        ..record(const ReadingDestination(page: 5, x: 0, y: 0, zoom: 1));
      await db.saveState('file:///a/Alpha.pdf', destination, history);
      await db.relinkDocument(
        'file:///a/Alpha.pdf',
        'file:///b/Alpha.pdf',
        'Alpha Book',
      );
      final relinked = await db.loadState('file:///b/Alpha.pdf');
      expect(relinked?.destination.page, 12);
      expect(relinked?.history.back.single.page, 5);
      expect(await db.loadState('file:///a/Alpha.pdf'), isNull);
      expect(await db.recentDocuments(), hasLength(2));

      await db.saveState(
        'file:///b/Alpha.pdf',
        destination,
        history,
        fitMode: 'actualSize',
        singlePage: true,
      );
      final layout = await db.loadState('file:///b/Alpha.pdf');
      expect(layout?.fitMode, 'actualSize');
      expect(layout?.singlePage, isTrue);

      await db.setMissing('file:///b/Alpha.pdf', true);
      final rows = await db.recentDocuments();
      expect(
        rows.singleWhere(
          (row) => row['id'] == 'file:///b/Alpha.pdf',
        )['missing'],
        1,
      );
      // Removing from the library never touches other documents.
      await db.removeDocument('file:///b/Alpha.pdf');
      expect(await db.recentDocuments(), hasLength(1));
      await db.close();
    } finally {
      await folder.delete(recursive: true);
    }
  });
}
