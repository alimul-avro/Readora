import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pdf_document/pdf_document.dart';

import 'outline_snapshot.dart';

/// Replaces a source PDF only after an explicit user confirmation. The
/// original is moved to a uniquely named backup, the candidate is verified and
/// only then swapped into place. On failure the backup is restored.
typedef FileRenamer = Future<void> Function(String from, String to);

/// Replaces a source PDF only after an explicit user confirmation. The
/// original is moved to a uniquely named backup, the candidate is verified and
/// only then swapped into place. On failure a copy of the backup is restored so
/// the backup itself is retained. [rename] is injectable so failure paths can
/// be tested without touching real permissions.
class SafePdfSave {
  const SafePdfSave({this.rename = _move});

  final FileRenamer rename;

  static Future<void> _move(String from, String to) async {
    FileSystemException? lastError;
    for (var attempt = 0; attempt < 4; attempt++) {
      try {
        await File(from).rename(to);
        return;
      } on FileSystemException catch (error) {
        lastError = error;
        if (attempt < 3) {
          await Future<void>.delayed(
            Duration(milliseconds: 90 * (attempt + 1)),
          );
        }
      }
    }
    // Cross-volume fallback: copy then delete source only after copy succeeds.
    try {
      await File(from).copy(to);
      await File(from).delete();
      return;
    } on FileSystemException {
      throw lastError ?? FileSystemException('Could not replace file.', from);
    }
  }

  Future<String> digestFile(String path) async =>
      (await sha256.bind(File(path).openRead()).first).toString();

  Future<({String backupPath, String digest})> replace({
    required String path,
    required String expectedSourceDigest,
    required Uint8List candidate,
    required String backupDirectory,
  }) async {
    final source = File(path);
    if (!await source.exists()) {
      throw FileSystemException('The PDF is missing.', path);
    }
    if (await digestFile(path) != expectedSourceDigest) {
      throw StateError(
        'The original PDF changed since it was opened. Reopen it before saving.',
      );
    }
    final parsed = PdfDocument.open(candidate);
    if (parsed.pageCount < 1) {
      throw StateError('The candidate PDF has no pages.');
    }
    final expectedOutline = PdfOutline.of(parsed).items;

    final folder = source.parent;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final temp = File(
      '${folder.path}${Platform.pathSeparator}.readora-$stamp.tmp',
    );
    final backupFolder = Directory(backupDirectory);
    await backupFolder.create(recursive: true);
    final backup = File(
      '${backupFolder.path}${Platform.pathSeparator}${source.uri.pathSegments.last}.$stamp.bak',
    );

    try {
      await temp.writeAsBytes(candidate, flush: true);
      final written = await temp.readAsBytes();
      if (sha256.convert(written) != sha256.convert(candidate)) {
        throw StateError('The staged PDF failed readback verification.');
      }
      final reopen = PdfDocument.open(written);
      if (reopen.pageCount != parsed.pageCount) {
        throw StateError('The staged PDF could not be reopened.');
      }
      if (!sameOutlineSnapshot(expectedOutline, PdfOutline.of(reopen).items)) {
        throw StateError(
          'The staged PDF outline did not match the verified candidate.',
        );
      }
      if (await digestFile(path) != expectedSourceDigest) {
        throw StateError(
          'The original changed while the replacement was staged.',
        );
      }
      await rename(source.path, backup.path);
      try {
        await rename(temp.path, path);
      } catch (_) {
        await _restore(backup, path);
        rethrow;
      }
      final finalDigest = await digestFile(path);
      if (finalDigest != sha256.convert(candidate).toString()) {
        // Restore the known-good original rather than leaving a bad file.
        try {
          await File(path).delete();
        } on FileSystemException {
          /* proceed to restore */
        }
        await _restore(backup, path);
        throw StateError(
          'The replaced PDF failed verification; the original was restored.',
        );
      }
      final restored = PdfDocument.open(await File(path).readAsBytes());
      if (restored.pageCount != parsed.pageCount ||
          !sameOutlineSnapshot(
            expectedOutline,
            PdfOutline.of(restored).items,
          )) {
        throw StateError(
          'The replaced PDF did not verify; the backup is at ${backup.path}.',
        );
      }
      return (backupPath: backup.path, digest: finalDigest);
    } finally {
      if (await temp.exists()) {
        try {
          await temp.delete();
        } on FileSystemException {
          /* leave the temp file */
        }
      }
    }
  }

  /// Copies the backup back so it remains available for manual recovery.
  Future<void> _restore(File backup, String path) async {
    try {
      await backup.copy(path);
    } on FileSystemException {
      await backup.rename(path);
    }
  }
}
