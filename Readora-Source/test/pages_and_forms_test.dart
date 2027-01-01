import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/bookmarks/outline_change.dart';
import 'package:readora/bookmarks/outline_diff.dart';
import 'package:readora/bookmarks/pdf_append.dart';
import 'package:readora/bookmarks/pdf_form.dart';
import 'package:readora/bookmarks/pdf_pages.dart';
import 'package:readora/markup/markup_exporter.dart';
import 'package:readora/markup/markup_models.dart';
import 'package:readora/markup/text_marks.dart';
import 'package:pdfrx/pdfrx.dart' show PdfDest, PdfDestCommand, PdfOutlineNode;

/// The smallest PDF with pages of these [widths], 200 high.
Uint8List _plainPdf(List<int> widths) {
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Count ${widths.length} /Kids [${[for (var i = 0; i < widths.length; i++) '${i + 3} 0 R'].join(' ')}] >>',
    for (final width in widths)
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $width 200] /Resources << >> >>',
  ];
  final text = StringBuffer('%PDF-1.7\n');
  final places = <int>[];
  for (final (index, object) in objects.indexed) {
    places.add(text.length);
    text.write('${index + 1} 0 obj\n$object\nendobj\n');
  }
  final start = text.length;
  text.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final place in places) {
    text.write('${'$place'.padLeft(10, '0')} 00000 n \n');
  }
  text.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$start\n%%EOF\n',
  );
  return Uint8List.fromList(text.toString().codeUnits);
}

void main() {
  late Directory dir;
  String at(String name) => '${dir.path}${Platform.pathSeparator}$name';
  setUp(() => dir = Directory.systemTemp.createTempSync('readora-pages-'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// A PDF whose pages are 100, 110, 120… wide, so that each can be told apart.
  String pages(String name, int count, {bool bookmarks = true}) {
    var bytes = _plainPdf([for (var i = 0; i < count; i++) 100 + i * 10]);
    if (bookmarks) {
      final editor = PdfEditor(PdfDocument.open(bytes));
      for (var i = 0; i < count; i++) {
        final top = editor.addOutlineItem('Page ${i + 1}', pageIndex: i);
        if (i == 1 && count > 2) {
          editor.addOutlineItem('Below 2', pageIndex: 2, parent: top);
        }
      }
      bytes = editor.save();
    }
    File(at(name)).writeAsBytesSync(bytes);
    return at(name);
  }

  PdfDocument open(String path, [String password = '']) =>
      PdfDocument.open(File(path).readAsBytesSync(), password: password);
  List<double> widths(PdfDocument document) => [
    for (var i = 0; i < document.pageCount; i++)
      document.page(i).mediaBox.width,
  ];
  List<Object?> shape(List<List<Object?>> outline) => [
    for (final item in outline)
      [item[0], item[1], shape(item[8]! as List<List<Object?>>)],
  ];

  test('pages are moved, turned and deleted in the same file', () async {
    final path = pages('a.pdf', 4);
    final before = File(path).readAsBytesSync();
    await appendToPdf(path, await fingerprint(path), [
      const PagesChange([3, 0, 2], {0: 90, 2: 270}),
    ]);
    final after = File(path).readAsBytesSync();
    expect(after.sublist(0, before.length), before);
    final saved = open(path);
    expect(widths(saved), [130, 100, 120]);
    expect([for (var i = 0; i < 3; i++) saved.page(i).rotation], [0, 90, 270]);
    // Page 2 is gone. Its bookmark opens the page of the one below it.
    expect(shape(outlineSnapshot(saved)), [
      ['Page 1', 1, <Object?>[]],
      [
        'Page 2',
        2,
        [
          ['Below 2', 2, <Object?>[]],
        ],
      ],
      ['Page 3', 2, <Object?>[]],
      ['Page 4', 0, <Object?>[]],
    ]);
    await expectLater(
      appendToPdf(path, await fingerprint(path), [const PagesChange([])]),
      throwsA(anything),
    );
    expect(File(path).readAsBytesSync(), after);
  });

  test('chosen pages move together', () {
    expect(movePages([0, 1, 2, 3], {1, 2}, back: false), [1, 2, 0, 3]);
    expect(movePages([0, 1, 2, 3], {1, 2}, back: true), [0, 3, 1, 2]);
    expect(movePages([0, 1, 2], {0, 1}, back: false), [0, 1, 2]);
    expect(placePages([0, 1, 2, 3], {0, 3}, 2), [1, 0, 3, 2]);
    expect(placePages([0, 1, 2], {0}, 99), [1, 2, 0]);
  });

  test('PDFs are merged with their bookmarks', () async {
    final a = pages('a.pdf', 2), b = pages('b.pdf', 3, bookmarks: false);
    final original = File(a).readAsBytesSync();
    await mergePdfs([
      (title: 'A', path: a, password: ''),
      (title: 'B', path: b, password: ''),
    ], at('m.pdf'));
    final merged = open(at('m.pdf'));
    expect(widths(merged), [100, 110, 100, 110, 120]);
    final outline = outlineSnapshot(merged);
    expect(outline.map((item) => (item[0], item[1])), [
      ('Page 1', 0),
      ('Page 2', 1),
      ('B', 2),
    ]);
    expect(File(a).readAsBytesSync(), original);
    File(at('broken.pdf')).writeAsStringSync('no PDF');
    await expectLater(
      mergePdfs([
        (title: 'A', path: a, password: ''),
        (title: 'Broken', path: at('broken.pdf'), password: ''),
      ], at('n.pdf')),
      throwsA(predicate((error) => '$error'.contains('Broken'))),
    );
    expect(File(at('n.pdf')).existsSync(), isFalse);
  });

  test('pages are taken out with their bookmarks', () async {
    final path = pages('a.pdf', 4);
    await extractPdfPages(path, at('part.pdf'), [1, 2]);
    final part = open(at('part.pdf'));
    expect(widths(part), [110, 120]);
    expect(shape(outlineSnapshot(part)), [
      [
        'Page 2',
        0,
        [
          ['Below 2', 1, <Object?>[]],
        ],
      ],
      ['Page 3', 1, <Object?>[]],
    ]);
    expect(readPageRanges('1-2, 4', 4), [
      [0, 1],
      [3],
    ]);
    expect(() => readPageRanges('3-9', 4), throwsFormatException);
    expect(() => readPageRanges('a', 4), throwsFormatException);
  });

  test('a smaller PDF keeps its pages and bookmarks', () async {
    final path = pages('a.pdf', 3);
    // Pages that were deleted are still inside, until it is made smaller.
    await appendToPdf(path, await fingerprint(path), [
      const PagesChange([0, 2]),
    ]);
    final sizes = await shrinkPdf(path, at('s.pdf'), ShrinkLevel.lossless);
    expect(sizes.after, lessThan(sizes.before));
    final small = open(at('s.pdf'));
    expect(widths(small), [100, 120]);
    expect(shape(outlineSnapshot(small)), shape(outlineSnapshot(open(path))));
  });

  test('a form is read, filled in and saved', () async {
    final path = pages('f.pdf', 2, bookmarks: false);
    final editor = PdfEditor(open(path))
      ..addTextField(1, 'fullName', const PdfRect(10, 100, 90, 120))
      ..addTextField(
        0,
        'remarks',
        const PdfRect(10, 20, 90, 60),
        multiline: true,
      )
      ..addCheckBoxField(0, 'agree', const PdfRect(10, 150, 20, 160))
      ..addRadioGroup(0, 'size', const [
        (PdfRect(10, 100, 20, 110), 'small'),
        (PdfRect(30, 100, 40, 110), 'large'),
      ]);
    File(path).writeAsBytesSync(editor.save());
    expect((await readContent(path)).form, isTrue);
    final fields = await readForm(path);
    expect(fields.map((field) => (field.name, field.kind)), [
      ('agree', FormKind.check),
      ('size', FormKind.radio),
      ('remarks', FormKind.text),
      ('fullName', FormKind.text),
    ]);
    expect(fields.last.label, 'full Name');
    expect(fields.last.places.single, (
      page: 2,
      rect: (10.0, 100.0, 90.0, 120.0),
    ));
    expect(fields[1].places.length, 2);

    await appendToPdf(path, await fingerprint(path), [
      const FormChange({
        'agree': true,
        'size': ['large'],
        'remarks': 'one\ntwo',
        'fullName': 'Ada নোট',
      }),
    ]);
    final after = {for (final f in await readForm(path)) f.name: f};
    expect(after['agree']!.checked, isTrue);
    expect(after['size']!.selected, ['large']);
    expect(after['remarks']!.text, 'one\ntwo');
    expect(after['fullName']!.text, 'Ada নোট');
    await appendToPdf(path, await fingerprint(path), [
      const FormChange({'agree': false}),
    ]);
    expect(
      (await readForm(path)).firstWhere((f) => f.name == 'agree').checked,
      isFalse,
    );
  });

  test('bookmark colors are saved, read and removed', () async {
    final path = pages('c.pdf', 3);
    BookmarkNode node(String title, int page, [List<BookmarkNode>? below]) =>
        BookmarkNode(
          id: title,
          title: title,
          payload: PdfOutlineNode(
            title: title,
            dest: PdfDest(page, PdfDestCommand.fit, null),
            children: const [],
          ),
          children: below ?? const [],
        );
    final tree = [
      node('Page 1', 1),
      node('Page 2', 2, [node('Below 2', 3)]),
      node('Page 3', 3),
    ];
    final painted = withColors(tree, {'Page 1': 0xE5484D, 'Below 2': 0x2E86DE});
    final diff = diffOutline(tree, painted, const {});
    expect(diff.steps.whereType<OutlineColorStep>().length, 2);
    expect(diff.steps.length, 2);
    await appendToPdf(path, await fingerprint(path), [
      OutlineChange(diff.steps),
    ]);
    final colors = (await readContent(path)).colors;
    expect(colors, [
      [0xE5484D, <Object?>[]],
      [
        null,
        [
          [0x2E86DE, <Object?>[]],
        ],
      ],
      [null, <Object?>[]],
    ]);
    expect(colorsById(tree, colors), {'Page 1': 0xE5484D, 'Below 2': 0x2E86DE});
    expect(colorsById(tree.take(2).toList(), colors), isEmpty);

    final cleared = [painted.first.withColor(null), ...painted.skip(1)];
    await appendToPdf(path, await fingerprint(path), [
      OutlineChange(diffOutline(painted, cleared, const {}).steps),
    ]);
    expect(((await readContent(path)).colors.first! as List).first, isNull);
  });

  test('a new bookmark can have a color at once', () async {
    final path = pages('c.pdf', 2, bookmarks: false);
    final added = BookmarkNode(
      id: 'n',
      title: 'New',
      color: 0x2F9E58,
      payload: const PdfOutlineNode(
        title: 'New',
        dest: PdfDest(2, PdfDestCommand.fit, null),
        children: [],
      ),
    );
    await appendToPdf(path, await fingerprint(path), [
      OutlineChange(diffOutline(const [], [added], const {}).steps),
    ]);
    expect(((await readContent(path)).colors.single! as List).first, 0x2F9E58);
  });

  test('highlight colors and the lines of a mark are kept', () async {
    final path = pages('h.pdf', 1, bookmarks: false);
    await appendToPdf(path, await fingerprint(path), [
      MarksChange(
        add: [
          TextMark(
            page: 1,
            kind: MarkKind.highlight,
            rects: const [(10, 100, 90, 112), (10, 80, 40, 92)],
            text: '',
            color: 0x8BE36B,
            name: TextMark.newName(),
          ),
        ],
      ),
    ]);
    final read = (await readMarks(path)).single;
    expect(read.color, 0x8BE36B);
    expect(read.rects, [(10.0, 100.0, 90.0, 112.0), (10.0, 80.0, 40.0, 92.0)]);
  });

  group('pen', () {
    const pen = MarkupShape(
      id: 'p',
      page: 1,
      type: MarkupTool.pen,
      x1: 10,
      y1: 20,
      x2: 50,
      y2: 60,
      colorValue: 0xFFE53935,
      points: [10, 20, 50, 20, 50, 60],
    );

    test('a drawing is stored and found where its line is', () {
      final read = MarkupShape.decode(pen.encode())!;
      expect(read.points, pen.points);
      expect(read.hitTest(30, 21), isTrue);
      expect(read.hitTest(20, 50), isFalse);
      expect(read.isSignificant, isTrue);
      final shape = MarkupShape(
        id: 'd',
        page: 1,
        type: MarkupTool.pen,
        x1: 5,
        y1: 5,
        x2: 5,
        y2: 5,
        colorValue: 0xFF000000,
        points: [5, 5],
      ).extended(1, 9).extended(1.1, 9.1);
      expect(shape.points, [5, 5, 1, 9]);
      expect((shape.x1, shape.y1, shape.x2, shape.y2), (1.0, 5.0, 5.0, 9.0));
    });

    test('a drawing turns with its page', () {
      // A page of 100 by 200, turned clockwise once: 200 by 100.
      final once = pen.turned(1, 100, 200);
      expect(once.points, [180, 10, 180, 50, 140, 50]);
      expect((once.x1, once.y1, once.x2, once.y2), (140.0, 10.0, 180.0, 50.0));
      expect(pen.turned(4, 100, 200).points, pen.points);
      final back = once.turned(3, 200, 100);
      expect(back.points, pen.points);
    });

    test(
      'drawings are exported where they are seen on a turned page',
      () async {
        for (final turn in [0, 90, 180, 270]) {
          final path = pages('t$turn.pdf', 1, bookmarks: false);
          if (turn > 0) {
            await appendToPdf(path, await fingerprint(path), [
              PagesChange(const [0], {0: turn}),
            ]);
          }
          final shown = turn % 180 == 0 ? (100.0, 200.0) : (200.0, 100.0);
          // The same place on the paper, as it is seen after turning.
          final shape = pen.turned(turn ~/ 90, 100, 200);
          expect(shape.x2, lessThanOrEqualTo(shown.$1));
          await appendToPdf(path, await fingerprint(path), [
            MarkupChange([shape.encode()]),
          ]);
          final ink = open(path).page(0).annotations.single;
          expect(ink.subtype, 'Ink');
          expect(ink.rect.left, closeTo(10, 10), reason: '$turn');
          expect(ink.rect.top, closeTo(180, 10), reason: '$turn');
          expect(ink.rect.right, closeTo(50, 10), reason: '$turn');
          expect(ink.rect.bottom, closeTo(140, 10), reason: '$turn');
        }
      },
    );
  });
}
