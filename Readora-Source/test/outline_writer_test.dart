import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/outline_writer.dart';

Uint8List makePdf() {
  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  void object(int n, String body) {
    offsets.add(buffer.length);
    buffer.write('$n 0 obj\n$body\nendobj\n');
  }

  object(1, '<< /Type /Catalog /Pages 2 0 R >>');
  object(2, '<< /Type /Pages /Count 1 /Kids [3 0 R] >>');
  object(
    3,
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << >> >>',
  );
  final xref = buffer.length;
  buffer.write('xref\n0 4\n0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer.write('trailer\n<< /Size 4 /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(ascii.encode(buffer.toString()));
}

void main() {
  test('appends real outlines and preserves earlier bookmarks', () {
    final original = makePdf();
    const writer = OutlineWriter();
    final once = writer.addRootBookmark(original, 'Chapter 1', 0);
    final twice = writer.addRootBookmark(once, 'Chapter 2', 0);
    final document = PdfDocument.open(twice);
    final outline = PdfOutline.of(document);
    expect(document.pageCount, 1);
    expect(outline.items.map((item) => item.title), ['Chapter 1', 'Chapter 2']);
    expect(outline.items.last.destination?.pageIndex, 0);
    expect(twice.sublist(0, original.length), original);
  });

  test('creates and edits a nested outline without changing siblings', () {
    const writer = OutlineWriter();
    var bytes = writer.addRootBookmark(makePdf(), 'Chapter', 0);
    bytes = writer.addBookmark(bytes, 'Section', 0, parentPath: [0]);
    bytes = writer.addBookmark(bytes, 'Topic', 0, parentPath: [0, 0]);
    bytes = writer.rename(bytes, [0, 0, 0], 'Renamed topic');
    bytes = writer.changeDestination(bytes, [0, 0], 0);
    var outline = PdfOutline.of(PdfDocument.open(bytes));
    expect(
      outline.items.single.children.single.children.single.title,
      'Renamed topic',
    );
    bytes = writer.delete(bytes, [0, 0, 0]);
    outline = PdfOutline.of(PdfDocument.open(bytes));
    expect(outline.items.single.children.single.title, 'Section');
    expect(outline.items.single.children.single.children, isEmpty);
  });

  test('reorders bookmarks within the same parent', () {
    const writer = OutlineWriter();
    var bytes = writer.addRootBookmark(makePdf(), 'A', 0);
    bytes = writer.addRootBookmark(bytes, 'B', 0);
    bytes = writer.moveWithinParent(bytes, [0], 1);
    expect(
      PdfOutline.of(PdfDocument.open(bytes)).items.map((item) => item.title),
      ['B', 'A'],
    );
  });

  test('rejects invalid titles and destinations', () {
    const writer = OutlineWriter();
    expect(
      () => writer.addRootBookmark(makePdf(), '  ', 0),
      throwsArgumentError,
    );
    expect(
      () => writer.addRootBookmark(makePdf(), 'Chapter', 1),
      throwsRangeError,
    );
  });
}
