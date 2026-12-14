// Generates a large but structurally valid PDF for Android memory testing.
//
// Usage: dart run tool/make_large_pdf.dart <output.pdf> [megabytes]
//
// The file is written incrementally through a RandomAccessFile, so generating a
// 390 MB document costs a few hundred kilobytes of Dart heap.
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final outPath = args.isNotEmpty ? args.first : 'large-test.pdf';
  final targetMb = args.length > 1 ? int.parse(args[1]) : 390;

  final file = File(outPath);
  file.parent.createSync(recursive: true);
  final raf = file.openSync(mode: FileMode.write);
  var pos = 0;

  void write(String text) {
    final bytes = utf8.encode(text);
    raf.writeFromSync(bytes);
    pos += bytes.length;
  }

  void writeBytes(List<int> bytes) {
    raf.writeFromSync(bytes);
    pos += bytes.length;
  }

  // One page per ~4 MB keeps the page tree small while reaching the target size.
  final perPage = 4 * 1024 * 1024;
  final pages = (targetMb * 1024 * 1024 / perPage).ceil().clamp(1, 5000);
  final objectCount = 2 + pages * 2;
  final offsets = List<int>.filled(objectCount + 1, 0);

  write('%PDF-1.7\n%\u00e2\u00e3\u00cf\u00d3\n');

  // 1: catalog
  offsets[1] = pos;
  write('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');

  // 2: page tree
  offsets[2] = pos;
  final kids = StringBuffer();
  for (var i = 0; i < pages; i++) {
    if (i > 0) kids.write(' ');
    kids.write('${3 + i * 2} 0 R');
  }
  write('2 0 obj\n<< /Type /Pages /Kids [$kids] /Count $pages >>\nendobj\n');

  final paddingLine = '%${'Readora large document test filler ' * 20}\n';
  final paddingBytes = utf8.encode(paddingLine);
  final chunk = List<int>.generate(
    paddingBytes.length * 64,
    (i) => paddingBytes[i % paddingBytes.length],
  );

  for (var i = 0; i < pages; i++) {
    final pageObj = 3 + i * 2;
    final contentObj = pageObj + 1;
    offsets[pageObj] = pos;
    write(
      '$pageObj 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] '
      '/Resources << >> /Contents $contentObj 0 R >>\nendobj\n',
    );
    offsets[contentObj] = pos;
    write('$contentObj 0 obj\n<< /Length $perPage >>\nstream\n');
    var written = 0;
    while (written < perPage) {
      final take = (perPage - written) < chunk.length
          ? perPage - written
          : chunk.length;
      writeBytes(take == chunk.length ? chunk : chunk.sublist(0, take));
      written += take;
    }
    write('\nendstream\nendobj\n');
  }

  final xrefPos = pos;
  write('xref\n0 ${objectCount + 1}\n');
  write('0000000000 65535 f \n');
  for (var i = 1; i <= objectCount; i++) {
    write('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
  }
  write(
    'trailer\n<< /Size ${objectCount + 1} /Root 1 0 R >>\n'
    'startxref\n$xrefPos\n%%EOF\n',
  );

  raf.closeSync();
  final mb = (file.lengthSync() / (1024 * 1024)).toStringAsFixed(1);
  stdout.writeln('wrote $outPath ($mb MB, $pages pages)');
}
