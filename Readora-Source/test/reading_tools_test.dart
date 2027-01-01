import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/bookmarks/bookmark_text.dart';
import 'package:readora/bookmarks/contents_finder.dart';
import 'package:readora/core/app_lock.dart';
import 'package:readora/markup/text_marks.dart';
import 'package:readora/platform/speech.dart';
import 'package:readora/reader/document_view.dart';
import 'package:readora/reader/page_reading.dart';
import 'package:readora/reader/read_aloud.dart';
import 'package:readora/reader/reader_shortcuts.dart';
import 'package:readora/reader/reading_filters.dart';

/// A page with [lines] of text: where each starts, its height and its text. Letters are as wide
/// as half their height.
PdfPageText pageOf(
  List<(double x, double top, double height, String text)> lines,
) {
  final text = StringBuffer();
  final rects = <PdfRect>[];
  for (final (x, top, height, line) in lines) {
    for (var i = 0; i < line.length; i++) {
      final left = x + i * height / 2;
      rects.add(PdfRect(left, top, left + height / 2, top - height));
    }
    text.writeln(line);
    rects.add(const PdfRect(0, 0, 0, 0));
  }
  return PdfPageText(
    pageNumber: 1,
    fullText: text.toString(),
    charRects: rects,
    fragments: [],
  );
}

class _FakeSpeech implements Speech {
  final List<String> said = [];
  Completer<bool>? now;

  void finish() => now!.complete(true);

  @override
  Future<bool> speak(String text, {double rate = 1}) {
    said.add(text);
    return (now = Completer<bool>()).future;
  }

  @override
  void stop() {
    if (now != null && !now!.isCompleted) now!.complete(false);
  }

  @override
  void dispose() => stop();
}

void main() {
  test('lines become paragraphs that fit any screen', () {
    final page = pageOf(const [
      (50, 700, 18, 'A heading'),
      (50, 660, 10, 'The first line of the text goes on and the word exam-'),
      (50, 648, 10, 'ple is joined again. It ends here.'),
      (50, 636, 10, 'This is the next paragraph, which is long enough too'),
      (50, 624, 10, 'and ends.'),
      (50, 590, 10, '• one'),
      (50, 578, 10, '• two'),
    ]);
    expect(paragraphsOf(page), [
      (text: 'A heading', heading: true),
      (
        text:
            'The first line of the text goes on and the word example is joined '
            'again. It ends here.',
        heading: false,
      ),
      (
        text: 'This is the next paragraph, which is long enough too and ends.',
        heading: false,
      ),
      (text: '• one', heading: false),
      (text: '• two', heading: false),
    ]);
    expect(textIn(page, const [(50, 695, 300, 700)]), isEmpty);
    expect(textIn(page, const [(50, 680, 300, 701)]), 'A heading');
  });

  test('sentences are cut where a reader would pause', () {
    expect(
      sentencesOf([
        (
          text: 'Dr. Rahman came. Was it late? It was 3.5 km away!',
          heading: false,
        ),
        (text: 'আমি বই পড়ি। সে গান গায়।', heading: false),
        (text: '* * *', heading: false),
      ]),
      [
        'Dr. Rahman came.',
        'Was it late?',
        'It was 3.5 km away!',
        'আমি বই পড়ি।',
        'সে গান গায়।',
      ],
    );
    final long = List.filled(200, 'word').join(' ');
    final pieces = sentencesOf([(text: long, heading: false)]);
    expect(pieces.every((piece) => piece.length <= 301), isTrue);
    expect(pieces.join(' '), long);
    expect(languageOf('আমি বই পড়ি'), 'bn');
    expect(languageOf('I read a book'), isNull);
  });

  test('a contents page becomes bookmarks on the right pages', () async {
    final contents = contentsOf(
      rowsOfPage(
        pageOf(const [
          (50, 700, 10, 'Contents'),
          (50, 680, 10, '1 Beginning ........'),
          (400, 680, 10, '1'),
          (70, 668, 10, '1.1 The first step'),
          (400, 668, 10, '2'),
          (50, 656, 10, '2 Middle'),
          (395, 656, 10, '12'),
          (50, 644, 10, '3 End of it'),
          (395, 644, 10, '20'),
        ]),
      ),
    );
    expect(contents.map((line) => (line.title, line.number)), [
      ('1 Beginning', 1),
      ('1.1 The first step', 2),
      ('2 Middle', 12),
      ('3 End of it', 20),
    ]);
    // Printed page 1 is page 5 of the PDF.
    final offset = await findPageOffset(contents, 3, 30, (page) async {
      final title = {5: '1 Beginning', 6: '1.1 The first step', 16: '2 Middle'};
      return [
        (text: title[page] ?? 'Other text', left: 50.0),
        (text: 'And more of it', left: 50.0),
      ];
    });
    expect(offset, 4);
    final entries = contentsToBookmarks(contents, offset!, 30);
    expect(entries.map((e) => (e.title, e.page)), [
      ('1 Beginning', 5),
      ('2 Middle', 16),
      ('3 End of it', 24),
    ]);
    expect(entries.first.children.single.page, 6);
    expect(countEntries(contentsToBookmarks(contents, offset, 16)), 3);
    // A table of numbers isn't one.
    expect(
      contentsOf([
        for (final n in [40, 3, 77, 12, 5, 60])
          (text: 'Row $n  $n', left: 50.0),
      ]),
      isEmpty,
    );
  });

  test('the time left needs chapters and a known pace', () {
    BookmarkMoveNode<int> node(
      int page, [
      List<BookmarkMoveNode<int>>? below,
    ]) => BookmarkMoveNode(
      id: '$page-${below?.length}',
      title: '$page',
      payload: page,
      children: below ?? const [],
    );
    int? end(List<BookmarkMoveNode<int>> tree, int page) =>
        chapterEnd(tree, page, 50, (node) => node.payload);
    final book = [
      node(1, [node(3), node(10), node(30)]),
    ];
    expect(end(book, 1), 3);
    expect(end(book, 12), 30);
    expect(end(book, 40), 51);
    expect(end([node(1)], 1), isNull);

    final pace = ReadingPace();
    expect(pace.timeLeft(3), isNull);
    pace
      ..left(const Duration(seconds: 2))
      ..left(const Duration(hours: 1));
    expect(pace.seconds, isNull);
    pace
      ..left(const Duration(seconds: 60))
      ..left(const Duration(seconds: 120));
    expect(pace.seconds, 90);
    expect(pace.timeLeft(4), '6 min left in this chapter');
    expect(pace.timeLeft(60), '1 h 30 min left in this chapter');
    expect(pace.timeLeft(0), isNull);
  });

  test('text is found across line breaks', () {
    final hits = findText('One big\ncat and a BIG  cat. Big dog.', 'big cat');
    expect(hits.map((hit) => hit.match), ['big cat', 'BIG cat']);
    expect(hits.first.before, 'One ');
    expect(findText('a.b', '.').length, 1);
    expect(findText('abc', '  '), isEmpty);
  });

  test('reading aloud goes on to the next pages and can be paused', () async {
    final speech = _FakeSpeech();
    final pages = <int>[];
    final reading = ReadAloud(
      pageCount: 3,
      sentencesOfPage: (page) async => const {
        1: ['One.', 'Two.'],
        2: <String>[],
        3: ['Three.'],
      }[page]!,
      onPage: pages.add,
      speech: speech,
    );
    Future<void> step() => pumpEventQueue();
    unawaited(reading.start(1));
    await step();
    expect(speech.said, ['One.']);
    reading.toggle();
    await step();
    expect(reading.playing, isFalse);
    reading.toggle();
    await step();
    expect(speech.said, ['One.', 'One.']);
    speech.finish();
    await step();
    speech.finish();
    await step();
    expect(speech.said.last, 'Three.');
    expect(pages, [2, 3]);
    speech.finish();
    await step();
    expect(reading.playing, isFalse);
    reading.dispose();
  });

  test('a scanned PDF is not read to its end in silence', () async {
    final problems = <String>[];
    final reading = ReadAloud(
      pageCount: 500,
      sentencesOfPage: (_) async => const [],
      onPage: (_) {},
      onProblem: problems.add,
      speech: _FakeSpeech(),
    );
    await reading.start(1);
    expect(reading.page, lessThan(10));
    expect(problems.single, contains('no text'));
    reading.dispose();
  });

  test('marks are listed as text in the order of the pages', () {
    TextMark mark(int page, double top, MarkKind kind, String text) => TextMark(
      page: page,
      kind: kind,
      rects: [(10, top - 10, 90, top)],
      text: text,
    );
    final text = marksToText('Book', [
      mark(2, 100, MarkKind.note, 'A note'),
      mark(1, 50, MarkKind.highlight, 'lower'),
      mark(1, 90, MarkKind.highlight, 'upper'),
    ]);
    expect(text, startsWith('Book'));
    expect(text.indexOf('upper'), lessThan(text.indexOf('lower')));
    expect(text.indexOf('lower'), lessThan(text.indexOf('A note')));
  });

  test('the view of a PDF is kept', () {
    const view = DocumentView(
      filters: ReadingFilterSettings(brightness: .8),
      twoPages: true,
    );
    final read = DocumentView.decode(view.encode());
    expect(read.twoPages, isTrue);
    expect(read.filters?.brightness, closeTo(.8, .01));
    expect(DocumentView.decode('nonsense').twoPages, isFalse);
  });

  group('shortcuts', () {
    tearDown(() => ReaderShortcuts.restore(null));

    test('every action can get a key, also those without one', () {
      const combo = KeyCombo(LogicalKeyboardKey.f9, control: true, alt: true);
      for (final action in ReaderShortcutAction.values) {
        ReaderShortcuts.restore(null);
        ReaderShortcuts.assign(action, combo);
        final saved = ReaderShortcuts.encode();
        ReaderShortcuts.restore(null);
        ReaderShortcuts.restore(saved);
        expect(
          ReaderShortcuts.keysFor(action),
          contains(combo),
          reason: action.name,
        );
      }
    });

    test('no two actions start with the same keys', () {
      final used = <KeyCombo, ReaderShortcutAction>{};
      for (final action in ReaderShortcutAction.values) {
        for (final combo in ReaderShortcuts.keysFor(action)) {
          expect(used[combo], isNull, reason: '${action.name} $combo');
          used[combo] = action;
        }
      }
    });
  });

  group('lock', () {
    test('only the right PIN opens, and guessing takes long', () async {
      final store = <String, String>{};
      AppLock make() => AppLock(
        read: (key) async => store[key],
        write: (key, value) async => store[key] = value,
      );
      final first = make();
      await first.load();
      expect(first.locked, isFalse);
      await first.setPin('2468');
      expect(store.values.join(), isNot(contains('2468')));

      final lock = make();
      await lock.load();
      expect(lock.locked, isTrue);
      expect(await lock.check('2468'), isTrue);
      for (var i = 0; i < 5; i++) {
        expect(await lock.check('1111'), isFalse);
      }
      expect(lock.wait, greaterThan(const Duration(seconds: 20)));
      expect(await lock.check('2468'), isFalse);
      await lock.remove();
      final after = make();
      await after.load();
      expect(after.enabled, isFalse);
    });

    testWidgets('the app is hidden until the PIN is right', (tester) async {
      final store = <String, String>{};
      final lock = AppLock(
        read: (key) async => store[key],
        write: (key, value) async => store[key] = value,
      );
      await tester.runAsync(() async {
        await lock.load();
        await lock.setPin('1357');
      });
      await tester.pumpWidget(
        MaterialApp(
          home: const Scaffold(body: Text('Secret')),
          builder: (context, child) => AppLockGate(lock: lock, child: child!),
        ),
      );
      expect(find.text('Secret'), findsOneWidget);
      lock.lock();
      await tester.pump();
      expect(find.text('Secret'), findsNothing);
      await tester.enterText(find.byType(TextField), '1111');
      await tester.runAsync(() async {
        await tester.tap(find.text('Unlock'));
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      await tester.pump();
      expect(find.text('This PIN is wrong.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '1357');
      await tester.runAsync(() async {
        await tester.tap(find.text('Unlock'));
        await Future<void>.delayed(const Duration(seconds: 2));
      });
      await tester.pump();
      expect(find.text('Secret'), findsOneWidget);
    });
  });
}
