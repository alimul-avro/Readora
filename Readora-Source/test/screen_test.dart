// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:pdf_document/pdf_document.dart' as doc;
import 'package:pdfrx/pdfrx.dart';
import 'package:readora/bookmarks/outline_change.dart';
import 'package:readora/bookmarks/outline_diff.dart';
import 'package:readora/bookmarks/pdf_append.dart';
import 'package:readora/core/look.dart';
import 'package:readora/core/preferences.dart';
import 'package:readora/main.dart';
import 'package:readora/markup/text_marks.dart';
import 'package:readora/reader/page_scrollbar.dart';
import 'package:readora/reader/reading_filters.dart';
import 'package:readora/storage/reader_database.dart';
import 'package:readora/workspace/work_journal.dart';

import 'outline_helper.dart';
import 'plain_pdf.dart';

class _Folders extends PathProviderPlatform {
  _Folders(this.path);
  final String path;
  @override
  Future<String?> getApplicationCachePath() async => path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
  @override
  Future<String?> getTemporaryPath() async => path;
}

/// The library that draws the pages. Without it these tests are skipped.
String? _pdfium() {
  final set = Platform.environment['PDFIUM'];
  for (final path in [
    ?set,
    r'build\windows\x64\runner\Release\pdfium.dll',
    r'D:\Projects\ARVION\build\windows\x64\runner\Release\pdfium.dll',
  ]) {
    if (File(path).existsSync()) return path;
  }
  return null;
}

void main() {
  final pdfium = _pdfium();
  if (pdfium == null) {
    test('the reader with real PDFs', () {}, skip: 'pdfium.dll is missing');
    return;
  }
  late Directory dir;
  late ReaderDatabase database;
  String at(String name) => '${dir.path}${Platform.pathSeparator}$name';
  String idOf(String path) => Uri.file(path).toString();

  setUp(() {
    Pdfrx.pdfiumModulePath = pdfium;
    dir = Directory.systemTemp.createTempSync('readora-screen-');
    PathProviderPlatform.instance = _Folders(dir.path);
    database = ReaderDatabase(NativeDatabase.memory());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async => call.method == 'getId' ? 1 : null,
        );
  });
  tearDown(() async {
    await database.close();
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // PDFium may let go of a file a little later.
    }
  });

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue, reason: 'It took too long.');
  }

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderScreen(
          database: database,
          themeMode: ThemeMode.light,
          onThemeChanged: (_) async {},
        ),
      ),
    );
  }

  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(seconds: 3));
  }

  testWidgets('PDFium sees a changed bookmark destination', (tester) async {
    await tester.runAsync(() async {
      final bytes = File('test/fixtures/sample.pdf').readAsBytesSync();
      final document = await PdfDocument.openData(
        const OutlineWriter().changeDestination(bytes, [0], 1),
      );
      final chapter = (await document.loadOutline()).single;
      expect(document.pages.length, 2);
      expect(chapter.title, 'Existing Chapter');
      expect(chapter.dest?.pageNumber, 2);
      expect(chapter.children.single.title, 'Existing Section');
      expect(chapter.children.single.dest?.pageNumber, 2);
      await document.dispose();
    });
  });

  testWidgets(
    'work from last time comes back and goes into the PDF, and only one tab is opened',
    (tester) async {
      final one = plainPdf(at('one.pdf'), 5);
      final two = plainPdf(at('two.pdf'), 3);
      await tester.runAsync(() async {
        await database.ensureDocument(idOf(one), 'one.pdf');
        await database.ensureDocument(idOf(two), 'two.pdf');
        await database.saveWorkspaceTabs([
          (documentId: idOf(one), name: 'one.pdf', isActive: true),
          (documentId: idOf(two), name: 'two.pdf', isActive: false),
        ]);
        final outline = await Future(() async {
          final document = await PdfDocument.openFile(one);
          final nodes = await document.loadOutline();
          await document.dispose();
          return nodes;
        });
        List<BookmarkNode> tree(List<PdfOutlineNode> nodes, String above) => [
          for (final (index, node) in nodes.indexed)
            BookmarkNode(
              id: '$above$index',
              title: node.title,
              payload: node,
              children: tree(node.children, '$above$index.'),
            ),
        ];
        final saved = tree(outline, '');
        final work = WorkJournal(
          saved: saved,
          tree: [
            saved.first.copyWith(title: 'Renamed before the crash'),
            ...saved.skip(1),
          ],
          pages: const {},
          added: [
            TextMark(
              page: 2,
              kind: MarkKind.note,
              rects: const [(10, 10, 30, 30)],
              text: 'Kept note',
              name: TextMark.newName(),
            ),
          ],
        );
        await database.setSetting(
          WorkJournal.settingKey(idOf(one)),
          await work.encode(),
        );
      });
      await start(tester);
      String firstTitle() =>
          '${outlineSnapshot(doc.PdfDocument.open(File(one).readAsBytesSync())).first.first}';
      await until(tester, () => firstTitle() == 'Renamed before the crash');
      final content = await tester.runAsync(() => readContent(one));
      expect(content!.marks.single.text, 'Kept note');
      expect(find.text('two.pdf'), findsWidgets);

      // The other tab opens when it is chosen.
      await tester.tap(find.text('two.pdf').first);
      await until(
        tester,
        () => tester
            .widgetList<PdfViewer>(find.byType(PdfViewer))
            .any((viewer) => '${viewer.key}'.contains('two.pdf')),
      );
      final row = await tester.runAsync(database.recentDocuments);
      expect(row!.firstWhere((r) => r['name'] == 'one.pdf')['page_count'], 5);
      final kept = await tester.runAsync(
        () => database.setting(WorkJournal.settingKey(idOf(one))),
      );
      expect((jsonDecode(kept!) as Map)['added'], isEmpty);
      await stop(tester);
    },
  );

  testWidgets('a PDF that another program changed is loaded again', (
    tester,
  ) async {
    final path = plainPdf(at('book.pdf'), 3);
    await tester.runAsync(() async {
      await database.ensureDocument(idOf(path), 'book.pdf');
      await database.saveWorkspaceTabs([
        (documentId: idOf(path), name: 'book.pdf', isActive: true),
      ]);
    });
    await start(tester);
    await until(tester, () => find.textContaining('/ 3').evaluate().isNotEmpty);
    await tester.runAsync(
      () async => appendToPdf(path, await fingerprint(path), [
        MarksChange(
          add: [
            TextMark(
              page: 1,
              kind: MarkKind.note,
              rects: const [(10, 10, 30, 30)],
              text: 'From elsewhere',
              name: 'other',
            ),
          ],
          remove: const [],
        ),
      ]),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await until(
      tester,
      () => find.textContaining('loaded again').evaluate().isNotEmpty,
    );
    await stop(tester);
  });

  testWidgets('every look and way of reading works with a real PDF', (
    tester,
  ) async {
    final one = plainPdf(at('part 1.pdf'), 4);
    plainPdf(at('part 2.pdf'), 3);
    await tester.runAsync(() async {
      await database.ensureDocument(idOf(one), 'part 1.pdf');
      await database.saveWorkspaceTabs([
        (documentId: idOf(one), name: 'part 1.pdf', isActive: true),
      ]);
    });
    Preferences.instance.attach(null, (_, _) async {});
    addTearDown(() => Preferences.instance.attach(null, (_, _) async {}));
    for (final choice in const [
      Look.paper, Look.bookEdges, Look.pageLine, Look.keepPictures, //
      Look.keepDarkPages, Look.quickRow, Look.buttonNames, Look.modeByTap,
      Look.progressLine, Look.clock, Look.chapterName, Look.paperTurn,
      Look.bigPointer, Look.nextFile, Look.nightByClock,
    ]) {
      choice.value = true;
    }
    Look.corners.value = 12;
    Look.darkEdges.value = .5;
    Look.nightFrom.value = 0;
    Look.nightTo.value = 24 * 60;
    Look.toolbarOpacity.value = .8;
    await start(tester);
    await until(
      tester,
      () => find.textContaining('1 / 4').evaluate().isNotEmpty,
    );
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(tester.takeException(), isNull);
    }

    Future<void> tool(String name) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle();
      await tester.enterText(find.byType(TextField).last, name);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle();
    }

    await settle();
    expect(
      tester.widget<ReadingFilter>(find.byType(ReadingFilter).first).settings,
      const TypeMatcher<ReadingFilterSettings>().having(
        (settings) => settings.dark,
        'dark',
        isTrue,
      ),
    );
    await tool('Single page mode');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle();
    expect(find.textContaining('2 / 4'), findsWidgets);
    await tool('Turn pages from side');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle();
    expect(find.textContaining('3 / 4'), findsWidgets);
    await tool('One column');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle();
    await tool('Full screen');
    await tool('Full screen');
    await tool('Next picture');
    await tool('Show or hide the scrollbar');
    expect(Look.scrollbar.value, 'always');
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await settle();
    final bar = tester.getRect(find.byType(PageScrollbar));
    await tester.dragFrom(
      bar.topRight + const Offset(-6, 20),
      Offset(0, bar.height),
    );
    await settle();
    expect(find.textContaining('4 / 4'), findsWidgets);
    await tool('Skim through');
    expect(find.text('Read here'), findsOneWidget);
    await tester.tap(find.text('Read here'));
    await settle();
    await tool('One paragraph');
    expect(find.text('Paragraphs'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await settle();
    await tool('Brightness and filters');
    expect(find.text('Save this mode…'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await settle();
    await tool('Toolbar for reading or study');
    expect(Look.toolbarSet.value, 'study');
    await tool('Toolbar buttons');
    expect(find.text('For study'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await settle();
    await tool('Next PDF of the folder');
    await until(tester, () => find.textContaining('/ 3').evaluate().isNotEmpty);
    await stop(tester);
  });
}
