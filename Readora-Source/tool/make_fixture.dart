import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../test/outline_helper.dart';

/// Writes test/fixtures/sample.pdf again. Run it in Readora-Source:
///   dart run tool/make_fixture.dart
Uint8List buildPdf() {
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
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] '
    '/Resources << /Font << /F1 5 0 R >> >> /Contents 6 0 R >>',
  );
  object(
    4,
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] '
    '/Resources << /Font << /F1 5 0 R >> >> /Contents 7 0 R >>',
  );
  object(5, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  object(
    6,
    '<< /Length 40 >>\nstream\nBT /F1 24 Tf 72 700 Td (Page one) Tj ET\nendstream',
  );
  object(
    7,
    '<< /Length 40 >>\nstream\nBT /F1 24 Tf 72 700 Td (Page two) Tj ET\nendstream',
  );
  final xref = buffer.length;
  buffer.write('xref\n0 8\n0000000000 65535 f \n');
  for (final offset in offsets) {
    buffer.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  buffer.write('trailer\n<< /Size 8 /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(ascii.encode(buffer.toString()));
}

void main() {
  const writer = OutlineWriter();
  var bytes = writer.addRootBookmark(buildPdf(), 'Existing Chapter', 0);
  bytes = writer.addBookmark(bytes, 'Existing Section', 1, parentPath: [0]);
  final file = File('test/fixtures/sample.pdf');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes);
  stdout.writeln('Wrote ${file.absolute.path} (${bytes.length} bytes)');
}
