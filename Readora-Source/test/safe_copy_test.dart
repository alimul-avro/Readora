import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/outline_writer.dart';
import 'package:readora/bookmarks/safe_copy.dart';

import 'outline_writer_test.dart' show makePdf;

void main() {
  late Directory dir;
  setUp(() async {
    final root = await Directory('.dart_tool/readora-tests')
        .create(recursive: true);
    dir = await root.createTemp('copy-');
  });
  tearDown(() async => dir.delete(recursive: true));

  test('writes a verified nested PDF copy without changing source', () async {
    final source = File('${dir.path}${Platform.pathSeparator}source.pdf');
    final initial = makePdf();
    await source.writeAsBytes(initial);
    const copies = SafePdfCopy();
    final digest = await copies.digestFile(source.path);
    const writer = OutlineWriter();
    var candidate = writer.addRootBookmark(initial, 'Chapter', 0);
    candidate = writer.addBookmark(candidate, 'Section', 0, parentPath: [0]);
    final saved = await copies.write(
      sourcePath: source.path,
      expectedSourceDigest: digest,
      directory: dir.path,
      candidate: candidate,
    );
    final outline = PdfOutline.of(PdfDocument.open(await saved.readAsBytes()));
    expect(outline.items.single.title, 'Chapter');
    expect(outline.items.single.children.single.title, 'Section');
    expect(await source.readAsBytes(), initial);
  });

  test('source change rejects save and leaves original intact', () async {
    final source = File('${dir.path}${Platform.pathSeparator}source.pdf');
    await source.writeAsBytes(makePdf());
    const copies = SafePdfCopy();
    final digest = await copies.digestFile(source.path);
    final candidate = const OutlineWriter().addRootBookmark(
      makePdf(),
      'Chapter',
      0,
    );
    await source.writeAsString('changed');
    await expectLater(
      copies.write(
        sourcePath: source.path,
        expectedSourceDigest: digest,
        directory: dir.path,
        candidate: candidate,
      ),
      throwsStateError,
    );
    expect(await source.readAsString(), 'changed');
    expect((await dir.list().toList()).length, 1);
  });

  test('rejects a non-PDF candidate without leaving a copy', () async {
    final source = File('${dir.path}${Platform.pathSeparator}source.pdf');
    final original = makePdf();
    await source.writeAsBytes(original);
    const copies = SafePdfCopy();
    final digest = await copies.digestFile(source.path);
    await expectLater(
      copies.write(
        sourcePath: source.path,
        expectedSourceDigest: digest,
        directory: dir.path,
        candidate: Uint8List.fromList('not a pdf'.codeUnits),
      ),
      throwsA(anything),
    );
    expect(await source.readAsBytes(), original);
    expect((await dir.list().toList()).length, 1);
  });

  test('fails clearly when the destination folder is unavailable', () async {
    final source = File('${dir.path}${Platform.pathSeparator}source.pdf');
    final original = makePdf();
    await source.writeAsBytes(original);
    const copies = SafePdfCopy();
    await expectLater(
      copies.write(
        sourcePath: source.path,
        expectedSourceDigest: await copies.digestFile(source.path),
        directory:
            '${dir.path}${Platform.pathSeparator}missing${Platform.pathSeparator}nested',
        candidate: const OutlineWriter().addRootBookmark(
          original,
          'Chapter',
          0,
        ),
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(await source.readAsBytes(), original);
  });
}
