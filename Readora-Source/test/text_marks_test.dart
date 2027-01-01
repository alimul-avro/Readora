import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart' as doc;
import 'package:pdfrx/pdfrx.dart';
import 'package:readora/bookmarks/pdf_append.dart';
import 'package:readora/markup/text_marks.dart';
import 'package:readora/reader/crop_margins.dart';

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('readora-marks-');
    file = File('${dir.path}${Platform.pathSeparator}a.pdf')
      ..writeAsBytesSync(File('test/fixtures/sample.pdf').readAsBytesSync());
  });
  tearDown(() => dir.deleteSync(recursive: true));

  TextMark mark(MarkKind kind, int page, String text) => TextMark(
    page: page,
    kind: kind,
    rects: const [(50, 100, 150, 112), (50, 80, 90, 92)],
    text: text,
    name: TextMark.newName(),
  );

  test('marks are saved as standard annotations and can be removed', () async {
    final marks = [
      mark(MarkKind.highlight, 1, ''),
      mark(MarkKind.underline, 2, ''),
      mark(MarkKind.note, 2, 'Ask about this, নোট'),
    ];
    final before = file.lengthSync();
    var digest = await appendToPdf(file.path, await fingerprint(file.path), [
      MarksChange(add: marks),
    ]);
    expect(file.lengthSync() - before, lessThan(16 * 1024));
    final pdf = doc.PdfDocument.open(file.readAsBytesSync());
    expect(pdf.page(0).annotations.map((a) => a.subtype), ['Highlight']);
    expect(
      pdf.page(1).annotations.map((a) => a.subtype),
      containsAll(['Underline', 'Text']),
    );

    final read = await readMarks(file.path);
    expect(read.map((m) => (m.page, m.kind)), [
      (1, MarkKind.highlight),
      (2, MarkKind.underline),
      (2, MarkKind.note),
    ]);
    expect(read.last.text, 'Ask about this, নোট');
    expect(read.every((m) => m.stored && m.shown), isTrue);
    for (var i = 0; i < 3; i++) {
      expect(read[i].isSame(marks[i]), isTrue);
      expect(read[i].isSame(marks[(i + 1) % 3]), isFalse);
    }

    // One by its name, as right after adding it, and one by what was read.
    digest = await appendToPdf(file.path, digest, [
      MarksChange(remove: [marks[0], read[2]]),
    ]);
    expect((await readMarks(file.path)).single.kind, MarkKind.underline);
  });

  test('a mark outside the document is refused', () async {
    await expectLater(
      appendToPdf(file.path, await fingerprint(file.path), [
        MarksChange(add: [mark(MarkKind.note, 3, 'x')]),
      ]),
      throwsRangeError,
    );
  });

  test('characters become one box for each line', () {
    PdfRect c(double x, double y) => PdfRect(x, y + 10, x + 6, y);
    expect(linesOf([c(0, 50), c(7, 51), c(14, 50), c(0, 35), c(7, 35)]), [
      (0, 50, 20, 61),
      (0, 35, 13, 45),
    ]);
    // The same height in the next column is another line.
    expect(linesOf([c(0, 50), c(200, 50)]), hasLength(2));
  });

  test('a note is found before the highlight below it', () {
    final highlight = mark(MarkKind.highlight, 1, '');
    final note = TextMark(
      page: 1,
      kind: MarkKind.note,
      rects: const [(60, 95, 80, 115)],
      text: 'n',
    );
    final marks = [note, highlight];
    expect(markAt(marks, 1, const PdfPoint(70, 105)), note);
    expect(markAt(marks, 1, const PdfPoint(120, 105)), highlight);
    expect(markAt(marks, 2, const PdfPoint(70, 105)), isNull);
    expect(markAt(marks, 1, const PdfPoint(120, 86)), isNull);
  });

  test('the content of a page is found between its margins', () {
    const width = 100, height = 80;
    final pixels = Uint8List(width * height * 4)
      ..fillRange(0, width * height * 4, 255);
    expect(contentWidth(pixels, width, height), isNull);
    void dot(int x, int y) =>
        pixels.fillRange((y * width + x) * 4, (y * width + x) * 4 + 3, 0);
    dot(3, 7); // Dust.
    for (var y = 20; y < 40; y++) {
      for (var x = 20; x < 75; x++) {
        dot(x, y);
      }
    }
    expect(contentWidth(pixels, width, height), (left: .2, right: .75));
  });
}
