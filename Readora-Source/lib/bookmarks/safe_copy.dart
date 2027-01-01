import 'dart:io';

import 'pdf_append.dart';

/// Writes a newly named copy, never replacing or modifying the source.
class SafePdfCopy {
  const SafePdfCopy();

  Future<File> write({
    required String sourcePath,
    required String expectedFingerprint,
    required String directory,
    required List<PdfChange> changes,
    String? customFileName,
    String password = '',
  }) async {
    Future<void> checkSource() async {
      if (await fingerprint(sourcePath) != expectedFingerprint) {
        throw StateError(
          'The original PDF changed since it was opened. Reopen it before saving.',
        );
      }
    }

    await checkSource();
    if (!await Directory(directory).exists()) {
      throw FileSystemException(
        'Destination folder is unavailable.',
        directory,
      );
    }
    final output = await _create(sourcePath, directory, customFileName);
    try {
      await copyPdf(sourcePath, output.path, changes, password: password);
      await checkSource();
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

  /// Creates an empty file with a name that wasn't taken.
  Future<File> _create(String source, String folder, String? wanted) async {
    final extension = RegExp(r'\.pdf$', caseSensitive: false);
    final custom = wanted
        ?.trim()
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
        .replaceFirst(extension, '');
    final own = File(source).uri.pathSegments.last.replaceFirst(extension, '');
    final base = custom == null || custom.isEmpty ? '${own}_readora' : custom;
    for (var i = 0; i < 1000; i++) {
      final file = File(
        '$folder${Platform.pathSeparator}$base${i == 0 ? '' : '_$i'}.pdf',
      );
      try {
        return await file.create(exclusive: true);
      } on PathExistsException {
        continue;
      }
    }
    throw StateError('Could not create a unique PDF copy.');
  }
}
