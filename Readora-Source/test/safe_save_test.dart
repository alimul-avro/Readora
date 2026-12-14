import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/outline_writer.dart';
import 'package:readora/bookmarks/safe_save.dart';

import 'outline_writer_test.dart' show makePdf;

void main() {
  late Directory dir;
  setUp(() async {
    final root = await Directory('.dart_tool/readora-tests')
        .create(recursive: true);
    dir = await root.createTemp('replace-');
  });
  tearDown(() async => dir.delete(recursive: true));

  test('replaces after verification and retains a backup', () async {
    final file = File('${dir.path}${Platform.pathSeparator}book.pdf');
    final original = makePdf();
    await file.writeAsBytes(original);
    const save = SafePdfSave();
    final candidate = const OutlineWriter().addRootBookmark(
      original,
      'Chapter',
      0,
    );
    final result = await save.replace(
      path: file.path,
      expectedSourceDigest: await save.digestFile(file.path),
      candidate: candidate,
      backupDirectory: '${dir.path}${Platform.pathSeparator}backups',
    );
    final saved = await file.readAsBytes();
    expect(saved, candidate);
    expect(await File(result.backupPath).readAsBytes(), original);
    expect(
      PdfOutline.of(PdfDocument.open(saved)).items.single.title,
      'Chapter',
    );
  });

  test('refuses to replace a changed source', () async {
    final file = File('${dir.path}${Platform.pathSeparator}book.pdf');
    final original = makePdf();
    await file.writeAsBytes(original);
    const save = SafePdfSave();
    final digest = await save.digestFile(file.path);
    final candidate = const OutlineWriter().addRootBookmark(
      original,
      'Chapter',
      0,
    );
    await file.writeAsString('changed');
    await expectLater(
      save.replace(
        path: file.path,
        expectedSourceDigest: digest,
        candidate: candidate,
        backupDirectory: '${dir.path}${Platform.pathSeparator}backups',
      ),
      throwsStateError,
    );
    expect(await file.readAsString(), 'changed');
  });

  test('rolls back and keeps the backup when replacement fails', () async {
    final file = File('${dir.path}${Platform.pathSeparator}book.pdf');
    final original = makePdf();
    await file.writeAsBytes(original);
    final backups = Directory('${dir.path}${Platform.pathSeparator}backups');
    final candidate = const OutlineWriter().addRootBookmark(
      original,
      'Chapter',
      0,
    );
    final failing = SafePdfSave(
      rename: (from, to) async {
        if (to == file.path && from.endsWith('.tmp')) {
          throw FileSystemException('simulated replacement failure', from);
        }
        await File(from).rename(to);
      },
    );
    await expectLater(
      failing.replace(
        path: file.path,
        expectedSourceDigest: await failing.digestFile(file.path),
        candidate: candidate,
        backupDirectory: backups.path,
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(await file.readAsBytes(), original);
    final retained = backups.listSync().whereType<File>().toList();
    expect(retained, hasLength(1));
    expect(await retained.single.readAsBytes(), original);
    expect(
      dir.listSync().where((entry) => entry.path.endsWith('.tmp')),
      isEmpty,
    );
  });

  test(
    'fails before touching the source when the backup cannot be kept',
    () async {
      final file = File('${dir.path}${Platform.pathSeparator}book.pdf');
      final original = makePdf();
      await file.writeAsBytes(original);
      // A file where the backup directory should be makes creation fail.
      final blocker = File('${dir.path}${Platform.pathSeparator}backups');
      await blocker.writeAsString('not a directory');
      const save = SafePdfSave();
      await expectLater(
        save.replace(
          path: file.path,
          expectedSourceDigest: await save.digestFile(file.path),
          candidate: const OutlineWriter().addRootBookmark(
            original,
            'Chapter',
            0,
          ),
          backupDirectory: blocker.path,
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await file.readAsBytes(), original);
    },
  );
}
