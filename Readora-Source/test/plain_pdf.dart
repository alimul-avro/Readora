import 'dart:io';
import 'dart:typed_data';

import 'package:pdf_document/pdf_document.dart';

/// Writes a PDF with [count] pages to [path]. Each has one line of text and a bookmark.
String plainPdf(
  String path,
  int count, {
  String Function(int page)? text,
  bool bookmarks = true,
}) {
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Count $count /Kids [${[for (var i = 0; i < count; i++) '${4 + i * 2} 0 R'].join(' ')}] >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  for (var i = 0; i < count; i++) {
    final line = text?.call(i + 1) ?? 'This is page ${i + 1}';
    final content = 'BT /F1 18 Tf 40 700 Td ($line) Tj ET';
    objects
      ..add(
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents ${5 + i * 2} 0 R /Resources << /Font << /F1 3 0 R >> >> >>',
      )
      ..add('<< /Length ${content.length} >>\nstream\n$content\nendstream');
  }
  final buffer = StringBuffer('%PDF-1.7\n');
  final places = <int>[];
  for (final (index, object) in objects.indexed) {
    places.add(buffer.length);
    buffer.write('${index + 1} 0 obj\n$object\nendobj\n');
  }
  final start = buffer.length;
  buffer.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final place in places) {
    buffer.write('${'$place'.padLeft(10, '0')} 00000 n \n');
  }
  buffer.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\nstartxref\n$start\n%%EOF\n',
  );
  var bytes = Uint8List.fromList(buffer.toString().codeUnits);
  if (bookmarks) {
    final editor = PdfEditor(PdfDocument.open(bytes));
    for (var i = 0; i < count; i++) {
      editor.addOutlineItem('Chapter ${i + 1}', pageIndex: i);
    }
    bytes = editor.save();
  }
  File(path).writeAsBytesSync(bytes);
  return path;
}
