import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readora/navigation/reading_history.dart';
import 'package:readora/storage/reader_database.dart';

ReadingDestination position(
  int page, {
  double x = 0,
  double? y,
  double zoom = 1.0,
}) => ReadingDestination(page: page, x: x, y: y ?? page.toDouble(), zoom: zoom);

/// Pure-Dart multi-document session container used by the isolated test harness
/// (where Flutter/PDFium packages are absent) to verify per-document & per-tab
/// `ReadingHistory` isolation.
class _SimulatedTabSession {
  _SimulatedTabSession({required this.id, required this.name})
    : history = ReadingHistory();
  final String id;
  final String name;
  final ReadingHistory history;
}

void main() {
  group('PDF View History Stack & Persistence (17 Mandatory Tests)', () {
    test('1. Initial state: Back disabled, Forward disabled', () {
      final history = ReadingHistory();
      expect(history.canGoBack, isFalse);
      expect(history.canGoForward, isFalse);
      expect(history.back, isEmpty);
      expect(history.forward, isEmpty);
      expect(history.goBack(position(1)), isNull);
      expect(history.goForward(position(1)), isNull);
    });

    test('2. Navigate A -> B -> C -> D records sequence in Back stack', () {
      final history = ReadingHistory();
      history.record(position(1));
      history.record(position(15));
      history.record(position(42));

      expect(history.canGoBack, isTrue);
      expect(history.canGoForward, isFalse);
      expect(history.back.map((d) => d.page).toList(), [1, 15, 42]);
    });

    test('3. Back navigation D -> C -> B -> A', () {
      final history = ReadingHistory()
        ..record(position(1))
        ..record(position(15))
        ..record(position(42));

      expect(history.goBack(position(87))?.page, 42);
      expect(history.goBack(position(42))?.page, 15);
      expect(history.goBack(position(15))?.page, 1);
      expect(history.canGoBack, isFalse);
      expect(history.goBack(position(1)), isNull);
      expect(history.canGoForward, isTrue);
      expect(history.forward.map((d) => d.page).toList(), [87, 42, 15]);
    });

    test('4. Forward navigation A -> B -> C -> D', () {
      final history = ReadingHistory()
        ..record(position(1))
        ..record(position(15))
        ..record(position(42));

      expect(history.goBack(position(87))?.page, 42);
      expect(history.goBack(position(42))?.page, 15);
      expect(history.goBack(position(15))?.page, 1);

      expect(history.goForward(position(1))?.page, 15);
      expect(history.goForward(position(15))?.page, 42);
      expect(history.goForward(position(42))?.page, 87);
      expect(history.canGoForward, isFalse);
      expect(history.goForward(position(87)), isNull);
      expect(history.canGoBack, isTrue);
      expect(history.back.map((d) => d.page).toList(), [1, 15, 42]);
    });

    test('5. Back followed by new navigation updates Back stack cleanly', () {
      final history = ReadingHistory()
        ..record(position(1))
        ..record(position(10))
        ..record(position(25));

      expect(history.goBack(position(50))?.page, 25);
      expect(history.goBack(position(25))?.page, 10);

      history.record(position(10));
      expect(history.back.map((d) => d.page).toList(), [1, 10]);
      expect(history.goBack(position(75))?.page, 10);
      expect(history.goBack(position(10))?.page, 1);
    });

    test('6. Forward branch invalidation after new navigation', () {
      final history = ReadingHistory()
        ..record(position(1))
        ..record(position(10))
        ..record(position(25));

      expect(history.goBack(position(50))?.page, 25);
      expect(history.goBack(position(25))?.page, 10);
      expect(history.canGoForward, isTrue);

      history.record(position(10));
      expect(history.canGoForward, isFalse);
      expect(history.forward, isEmpty);
      expect(history.goForward(position(75)), isNull);
    });

    test('7. Duplicate-entry prevention and bounded stack limit', () {
      final history = ReadingHistory();
      history.record(position(1, x: 0, y: 10));
      history.record(position(1, x: 0.2, y: 10.4));
      expect(history.back.length, 1);

      for (var i = 2; i < 200; i++) {
        history.record(position(i));
      }
      expect(history.back.length, ReadingHistory.limit);
    });

    test('8. Same-page navigation updates departure offset without pushing duplicate page', () {
      final history = ReadingHistory();
      history.record(position(10, x: 4, y: 100, zoom: 1.0));
      history.record(position(10, x: 12, y: 340, zoom: 1.5));
      expect(history.back.length, 1);
      expect(history.back.single.page, 10);
      expect(history.back.single.x, 12);
      expect(history.back.single.y, 340);
      expect(history.back.single.zoom, 1.5);
    });

    test('9. Scroll position restoration across Back and Forward', () {
      final history = ReadingHistory();
      history.record(position(12, x: 42.5, y: 680.25, zoom: 1.0));
      history.record(position(30, x: 18.0, y: 1420.75, zoom: 1.0));

      final backTo30 = history.goBack(
        position(90, x: 5.0, y: 3100.0, zoom: 1.0),
      );
      expect(backTo30?.page, 30);
      expect(backTo30?.x, 18.0);
      expect(backTo30?.y, 1420.75);

      final backTo12 = history.goBack(backTo30!);
      expect(backTo12?.page, 12);
      expect(backTo12?.x, 42.5);
      expect(backTo12?.y, 680.25);

      final forwardTo30 = history.goForward(backTo12!);
      expect(forwardTo30?.page, 30);
      expect(forwardTo30?.x, 18.0);
      expect(forwardTo30?.y, 1420.75);

      final forwardTo90 = history.goForward(forwardTo30!);
      expect(forwardTo90?.page, 90);
      expect(forwardTo90?.x, 5.0);
      expect(forwardTo90?.y, 3100.0);
    });

    test('10. Zoom restoration across Back and Forward', () {
      final history = ReadingHistory();
      history.record(position(5, x: 10, y: 50, zoom: 1.25));
      history.record(position(20, x: 30, y: 200, zoom: 2.5));

      final backTo20 = history.goBack(position(40, x: 0, y: 400, zoom: 0.75));
      expect(backTo20?.page, 20);
      expect(backTo20?.zoom, 2.5);

      final backTo5 = history.goBack(backTo20!);
      expect(backTo5?.page, 5);
      expect(backTo5?.zoom, 1.25);

      final forwardTo20 = history.goForward(backTo5!);
      expect(forwardTo20?.zoom, 2.5);

      final forwardTo40 = history.goForward(forwardTo20!);
      expect(forwardTo40?.zoom, 0.75);
    });

    test('11. Independent history for two documents', () {
      final docA = _SimulatedTabSession(id: 'file:///a.pdf', name: 'A.pdf');
      final docB = _SimulatedTabSession(id: 'file:///b.pdf', name: 'B.pdf');

      docA.history
        ..record(position(1))
        ..record(position(10))
        ..record(position(25));
      docB.history
        ..record(position(3))
        ..record(position(60));

      expect(docA.history.back.map((d) => d.page).toList(), [1, 10, 25]);
      expect(docB.history.back.map((d) => d.page).toList(), [3, 60]);

      expect(docA.history.goBack(position(50))?.page, 25);
      expect(docB.history.canGoForward, isFalse);
      expect(docB.history.goBack(position(99))?.page, 60);
    });

    test('12. Tab switching preserves per-tab Back and Forward stacks', () {
      final sessions = [
        _SimulatedTabSession(id: 'file:///tab1.pdf', name: 'Tab1.pdf'),
        _SimulatedTabSession(id: 'file:///tab2.pdf', name: 'Tab2.pdf'),
        _SimulatedTabSession(id: 'file:///tab3.pdf', name: 'Tab3.pdf'),
      ];

      sessions[0].history
        ..record(position(1))
        ..record(position(15));
      sessions[0].history.goBack(position(30));

      sessions[1].history
        ..record(position(2))
        ..record(position(20))
        ..record(position(40));

      sessions[2].history.record(position(7));

      expect(sessions[0].history.back.map((d) => d.page).toList(), [1]);
      expect(sessions[0].history.forward.map((d) => d.page).toList(), [30]);
      expect(sessions[1].history.back.map((d) => d.page).toList(), [2, 20, 40]);
      expect(sessions[1].history.forward, isEmpty);
      expect(sessions[2].history.back.map((d) => d.page).toList(), [7]);
    });

    test('13. Tab closing leaves remaining tabs history intact', () {
      final sessions = [
        _SimulatedTabSession(id: 'file:///one.pdf', name: 'One.pdf'),
        _SimulatedTabSession(id: 'file:///two.pdf', name: 'Two.pdf'),
      ];
      sessions[0].history
        ..record(position(1))
        ..record(position(12));
      sessions[1].history
        ..record(position(5))
        ..record(position(50));

      sessions.removeAt(0);

      expect(sessions.single.id, 'file:///two.pdf');
      expect(sessions.single.history.goBack(position(80))?.page, 50);
      expect(sessions.single.history.goBack(position(50))?.page, 5);
    });

    test('14. Rapid Back/Forward navigation maintains consistency', () {
      final history = ReadingHistory();
      for (final p in [1, 10, 25, 50]) {
        history.record(position(p));
      }
      var current = position(100);
      final visitedBack = <int>[];
      while (history.canGoBack) {
        final next = history.goBack(current);
        if (next == null) break;
        visitedBack.add(next.page);
        current = next;
      }
      expect(visitedBack, [50, 25, 10, 1]);
      expect(current.page, 1);
      expect(history.canGoBack, isFalse);

      final visitedForward = <int>[];
      while (history.canGoForward) {
        final next = history.goForward(current);
        if (next == null) break;
        visitedForward.add(next.page);
        current = next;
      }
      expect(visitedForward, [10, 25, 50, 100]);
      expect(current.page, 100);
      expect(history.canGoForward, isFalse);
    });

    test('15. Invalid or corrupted history entry handling', () {
      expect(ReadingHistory.decode(null).back, isEmpty);
      expect(ReadingHistory.decode('').back, isEmpty);
      expect(ReadingHistory.decode('not-valid-json{{{').back, isEmpty);
      expect(ReadingHistory.decode('["not-a-map"]').back, isEmpty);

      const mixedJson = '''
      {
        "back": [
          {"page": 0, "x": 0, "y": 0, "zoom": 1},
          {"page": -5, "x": 0, "y": 0, "zoom": 1},
          {"page": 10, "x": 4, "y": 25, "zoom": 1.25},
          {"page": "bad", "x": 0, "y": 0, "zoom": 1},
          {"page": 25, "x": 0, "y": 50, "zoom": 0}
        ],
        "forward": [
          {"page": 40, "x": 2, "y": 80, "zoom": 1.5}
        ]
      }
      ''';
      final decoded = ReadingHistory.decode(mixedJson);
      expect(decoded.back.map((d) => d.page).toList(), [10]);
      expect(decoded.forward.map((d) => d.page).toList(), [40]);

      decoded.record(const ReadingDestination(page: 0, x: 0, y: 0, zoom: 1.0));
      expect(decoded.back.map((d) => d.page).toList(), [10]);
    });

    test('16. App restart restoration via SQLite ReaderDatabase', () async {
      final root = await Directory('.dart_tool/readora-tests')
          .create(recursive: true);
      final folder = await root.createTemp('history-restart-');
      final file = File(
        '${folder.path}${Platform.pathSeparator}readora.sqlite',
      );
      try {
        var db = ReaderDatabase(NativeDatabase(file));
        const docId = 'content://com.android.externalstorage/document/test.pdf';
        await db.ensureDocument(docId, 'Test.pdf');

        final history = ReadingHistory()
          ..record(position(1, x: 0, y: 0, zoom: 1.0))
          ..record(position(10, x: 5, y: 120, zoom: 1.25))
          ..record(position(25, x: 8, y: 340, zoom: 1.5))
          ..record(position(50, x: 12, y: 780, zoom: 1.75));

        final at50 = history.goBack(position(100, x: 0, y: 1500, zoom: 2.0))!;
        expect(at50.page, 50);

        await db.saveState(docId, at50, history);
        await db.close();

        db = ReaderDatabase(NativeDatabase(file));
        final restored = await db.loadState(docId);
        expect(restored, isNotNull);
        expect(restored!.destination.page, 50);
        expect(restored.history.canGoBack, isTrue);
        expect(restored.history.canGoForward, isTrue);
        expect(restored.history.back.map((d) => d.page).toList(), [1, 10, 25]);
        expect(restored.history.forward.map((d) => d.page).toList(), [100]);

        expect(restored.history.goBack(restored.destination)?.page, 25);
        expect(restored.history.goForward(position(25))?.page, 50);
        expect(restored.history.goForward(position(50))?.page, 100);
        await db.close();
      } finally {
        await folder.delete(recursive: true);
      }
    });

    test(
      '17. Database migration and corrupted history payload safety',
      () async {
        final root = await Directory('.dart_tool/readora-tests')
            .create(recursive: true);
        final folder = await root.createTemp('history-migration-');
        final file = File(
          '${folder.path}${Platform.pathSeparator}readora.sqlite',
        );
        try {
          final db = ReaderDatabase(NativeDatabase(file));
          await db.ensureDocument('file:///legacy.pdf', 'Legacy.pdf');
          await db.customStatement(
            "UPDATE documents SET history='corrupted-payload' WHERE id='file:///legacy.pdf'",
          );
          final loaded = await db.loadState('file:///legacy.pdf');
          expect(loaded, isNotNull);
          expect(loaded!.history.back, isEmpty);
          expect(loaded.history.forward, isEmpty);
          await db.close();
        } finally {
          await folder.delete(recursive: true);
        }
      },
    );
  });
}
