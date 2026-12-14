import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pdf_document/pdf_document.dart';

import 'outline_snapshot.dart';

/// Writes a newly named copy, never replacing or modifying the source.
class SafePdfCopy {
  const SafePdfCopy();

  Future<String> digestFile(String path) async =>
      (await sha256.bind(File(path).openRead()).first).toString();

  Future<File> write({
    required String sourcePath,
    required String expectedSourceDigest,
    required String directory,
    required Uint8List candidate,
    String? customFileName,
  }) async {
    if (await digestFile(sourcePath) != expectedSourceDigest) {
      throw StateError(
        'The original PDF changed since it was opened. Reopen it before saving.',
      );
    }
    final parsed = PdfDocument.open(candidate);
    if (parsed.pageCount < 1) {
      throw StateError('The candidate PDF has no pages.');
    }
    final expectedOutline = PdfOutline.of(parsed).items;
    final folder = Directory(directory);
    if (!await folder.exists()) {
      throw FileSystemException(
        'Destination folder is unavailable.',
        directory,
      );
    }
    final separator = Platform.pathSeparator;
    final base = sourcePath
        .split(RegExp(r'[/\\]'))
        .last
        .replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
    final sanitizedCustom = customFileName
        ?.trim()
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
        .replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
    File? output;
    if (sanitizedCustom != null && sanitizedCustom.isNotEmpty) {
      for (var i = 0; i < 1000; i++) {
        final suffix = i == 0 ? '' : '_$i';
        final path = '${folder.path}$separator$sanitizedCustom$suffix.pdf';
        if (path.toLowerCase() == sourcePath.toLowerCase()) continue;
        final file = File(path);
        try {
          await file.create(exclusive: true);
          output = file;
          break;
        } on PathExistsException {
          continue;
        }
      }
    } else {
      for (var i = 0; i < 1000; i++) {
        final path =
            '${folder.path}$separator${base}_readora_${DateTime.now().microsecondsSinceEpoch}_$i.pdf';
        final file = File(path);
        try {
          await file.create(exclusive: true);
          output = file;
          break;
        } on PathExistsException {
          continue;
        }
      }
    }
    if (output == null) throw StateError('Could not create a unique PDF copy.');
    try {
      await output.writeAsBytes(candidate, flush: true);
      final saved = await output.readAsBytes();
      if (sha256.convert(saved) != sha256.convert(candidate)) {
        throw StateError('The saved copy did not match the candidate PDF.');
      }
      final reopened = PdfDocument.open(saved);
      if (reopened.pageCount != parsed.pageCount ||
          !sameOutlineSnapshot(
            expectedOutline,
            PdfOutline.of(reopened).items,
          )) {
        throw StateError('Saved PDF verification failed.');
      }
      if (await digestFile(sourcePath) != expectedSourceDigest) {
        throw StateError(
          'The original changed while the copy was being saved.',
        );
      }
      return output;
    } catch (_) {
      try {
        await output.delete();
      } on FileSystemException {
        /* Leave an incomplete copy rather than alter the original. */
      }
      rethrow;
    }
  }
}
