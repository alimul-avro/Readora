import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/bookmarks/outline_change.dart';
import 'package:readora/bookmarks/pdf_append.dart';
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
    final digest = await fingerprint(source.path);
    final saved = await copies.write(
      sourcePath: source.path,
      expectedFingerprint: digest,
      directory: dir.path,
      changes: const [
        OutlineChange([
          OutlineAddStep([], 'Chapter', 0),
          OutlineAddStep([0], 'Section', 0),
        ]),
      ],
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
    final digest = await fingerprint(source.path);
    await source.writeAsString('changed');
    await expectLater(
      copies.write(
        sourcePath: source.path,
        expectedFingerprint: digest,
        directory: dir.path,
        changes: const [
          OutlineChange([OutlineAddStep([], 'Chapter', 0)]),
        ],
      ),
      throwsStateError,
    );
    expect(await source.readAsString(), 'changed');
    expect((await dir.list().toList()).length, 1);
  });

  test('a change that fails leaves no copy', () async {
    final source = File('${dir.path}${Platform.pathSeparator}source.pdf');
    final original = makePdf();
    await source.writeAsBytes(original);
    const copies = SafePdfCopy();
    final digest = await fingerprint(source.path);
    await expectLater(
      copies.write(
        sourcePath: source.path,
        expectedFingerprint: digest,
        directory: dir.path,
        changes: const [
          OutlineChange([OutlineAddStep([], 'Chapter', 7)]),
        ],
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
        expectedFingerprint: await fingerprint(source.path),
        directory:
            '${dir.path}${Platform.pathSeparator}missing${Platform.pathSeparator}nested',
        changes: const [],
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(await source.readAsBytes(), original);
  });
}
