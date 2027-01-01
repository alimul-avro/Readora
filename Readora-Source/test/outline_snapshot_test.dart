import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/outline_change.dart';

import 'outline_helper.dart';

import 'outline_writer_test.dart' show makePdf;

Uint8List twoPagePdf() {
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  void object(int n, String body) {
    offsets.add(buffer.length);
    buffer.write('$n 0 obj\n$body\nendobj\n');
  }

  object(1, '<< /Type /Catalog /Pages 2 0 R >>');
  object(2, '<< /Type /Pages /Count 2 /Kids [3 0 R 4 0 R] >>');
  object(
    3,
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << >> >>',
  );
  object(
    4,
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << >> >>',
  );
  final xref = buffer.length;
  buffer.write('xref\n0 5\n0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer.write('trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(ascii.encode(buffer.toString()));
}

void main() {
  test('detects equal and differing saved outlines', () {
    const writer = OutlineWriter();
    OutlineSnapshot outlineOf(Uint8List bytes) =>
        outlineSnapshot(PdfDocument.open(bytes));
    bool same(Uint8List a, Uint8List b) =>
        sameOutlineSnapshot(outlineOf(a), outlineOf(b));
    expect(PdfDocument.open(twoPagePdf()).pageCount, 2);
    var candidate = writer.addRootBookmark(twoPagePdf(), 'Chapter', 0);
    candidate = writer.addBookmark(candidate, 'Section', 0, parentPath: [0]);
    expect(same(candidate, candidate), isTrue);
    expect(
      same(candidate, writer.rename(candidate, [0, 0], 'Renamed')),
      isFalse,
    );
    expect(
      same(candidate, writer.changeDestination(candidate, [0], 1)),
      isFalse,
    );
    final shape = [
      [
        'Chapter',
        [
          ['Section', <Object?>[]],
        ],
      ],
    ];
    expect(sameOutlineShape(outlineOf(candidate), shape), isTrue);
    expect(sameOutlineShape(outlineOf(twoPagePdf()), shape), isFalse);
    expect(makePdf().length, greaterThan(0));
  });
}
