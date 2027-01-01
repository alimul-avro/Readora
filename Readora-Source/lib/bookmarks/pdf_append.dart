import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pdf_cos/pdf_cos.dart'
    show CosDictionary, CosInteger, CosPasswordException;
import 'package:pdf_document/pdf_document.dart';

import 'mapped_file.dart';
import 'outline_change.dart';

/// Something to change in a PDF. Plain data, so that it can go to a worker isolate.
///
/// A PDF is changed by adding to its end. The bytes that were there stay as they are, so saving a
/// bookmark in a PDF of 500 MB writes a few KB, and a failed save is undone by cutting them off.
abstract class PdfChange {
  const PdfChange();

  /// Applies the change, and changes [outline] to what the saved file must contain.
  void apply(PdfDocument document, PdfEditor editor, OutlineSnapshot outline);

  /// How many pages there are afterwards, when there are [count] now.
  int pagesAfter(int count) => count;
}

/// What to add to the end of a PDF, and what the result must look like.
class PdfTail {
  const PdfTail(this.bytes, this.length, this.pageCount, this.outline);

  final Uint8List bytes;

  /// The length of the PDF that it belongs to.
  final int length;
  final int pageCount;
  final OutlineSnapshot outline;
}

/// Opens a PDF that may be changed. One with a password only opens with it.
PdfDocument openChangeable(Uint8List bytes, [String password = '']) {
  if (bytes.isEmpty) throw ArgumentError('The document contains no data.');
  final PdfDocument document;
  try {
    document = PdfDocument.open(bytes, password: password);
  } on CosPasswordException {
    throw UnsupportedError('This PDF needs its password.');
  }
  if (document.cos.isEncrypted) {
    // Without a password, the author locked it against changes.
    final encrypt = document.cos.resolve(document.cos.trailer['Encrypt']);
    final allowed = encrypt is CosDictionary
        ? document.cos.resolve(encrypt['P'])
        : null;
    if (password.isEmpty || allowed is! CosInteger || allowed.value & 8 == 0) {
      throw UnsupportedError('The author of this PDF does not allow changes.');
    }
  }
  if (PdfSignature.of(document).isNotEmpty) {
    throw UnsupportedError('Signed PDFs cannot be changed.');
  }
  if (document.pageCount < 1) throw StateError('The PDF has no pages.');
  return document;
}

/// Pure: changes nothing and keeps no reference to [bytes].
PdfTail buildPdfTail(
  Uint8List bytes,
  List<PdfChange> changes, {
  String password = '',
}) {
  final document = openChangeable(bytes, password);
  var pageCount = document.pageCount;
  final outline = outlineSnapshot(document);
  final editor = PdfEditor(document);
  for (final change in changes) {
    change.apply(document, editor, outline);
    pageCount = change.pagesAfter(pageCount);
  }
  return PdfTail(
    Uint8List.fromList(editor.saveTail()),
    bytes.length,
    pageCount,
    outline,
  );
}

/// Throws when [bytes] aren't the PDF that [tail] was made for, with the tail at its end.
void verifyPdfTail(Uint8List bytes, PdfTail tail, {String password = ''}) {
  if (bytes.length != tail.length + tail.bytes.length) {
    throw StateError('The saved PDF has a wrong size.');
  }
  for (var i = 0; i < tail.bytes.length; i++) {
    if (bytes[tail.length + i] != tail.bytes[i]) {
      throw StateError('The saved PDF could not be read back.');
    }
  }
  final saved = PdfDocument.open(bytes, password: password);
  if (saved.pageCount != tail.pageCount) {
    throw StateError('The page count changed.');
  }
  if (!sameOutlineSnapshot(tail.outline, outlineSnapshot(saved))) {
    throw StateError('The saved bookmarks could not be verified.');
  }
}

/// Tells quickly whether a file changed: its size, its time and the hash of both ends.
/// Hashing all of it would take seconds for a heavy PDF.
Future<String> fingerprint(String path) =>
    Isolate.run(() => fingerprintSync(path));

String fingerprintSync(String path) {
  const part = 64 * 1024;
  final file = File(path);
  final raf = file.openSync();
  try {
    final length = raf.lengthSync();
    final head = raf.readSync(part);
    raf.setPositionSync(length > part ? length - part : 0);
    final end = raf.readSync(part);
    return '$length-${file.lastModifiedSync().microsecondsSinceEpoch}-'
        '${sha256.convert([...head, ...end])}';
  } finally {
    raf.closeSync();
  }
}

void _expectUnchanged(String path, String expected) {
  if (fingerprintSync(path) != expected) {
    throw StateError(
      'The original PDF changed since it was opened. Reopen it before saving.',
    );
  }
}

void _append(
  String path,
  PdfTail tail,
  String password, [
  void Function(String path)? onWritten,
]) {
  final raf = File(path).openSync(mode: FileMode.append);
  var written = false;
  try {
    if (raf.lengthSync() != tail.length) {
      throw StateError('The PDF changed while it was being saved.');
    }
    written = true;
    raf.writeFromSync(tail.bytes);
    raf.flushSync();
    onWritten?.call(path);
    withFileBytes(
      path,
      (bytes) => verifyPdfTail(bytes, tail, password: password),
    );
  } catch (_) {
    if (written) {
      raf.truncateSync(tail.length);
      raf.flushSync();
    }
    rethrow;
  } finally {
    raf.closeSync();
  }
}

/// Saves [changes] into the PDF at [path] itself, without a second copy of it. When anything
/// fails, the file is as it was. Returns the new [fingerprint].
String appendToPdfSync(
  String path,
  String expected,
  List<PdfChange> changes, {
  String password = '',
  void Function(String path)? onWritten,
}) {
  _expectUnchanged(path, expected);
  final tail = withFileBytes(
    path,
    (bytes) => buildPdfTail(bytes, changes, password: password),
  );
  _expectUnchanged(path, expected);
  _append(path, tail, password, onWritten);
  return fingerprintSync(path);
}

Future<String> appendToPdf(
  String path,
  String expected,
  List<PdfChange> changes, {
  String password = '',
}) => Isolate.run(
  () => appendToPdfSync(path, expected, changes, password: password),
);

/// Writes the PDF at [source] with [changes] to the new file [target]. [source] stays as it is.
void copyPdfSync(
  String source,
  String target,
  List<PdfChange> changes, {
  String password = '',
}) {
  final tail = withFileBytes(
    source,
    (bytes) => buildPdfTail(bytes, changes, password: password),
  );
  File(source).copySync(target);
  _append(target, tail, password);
}

Future<void> copyPdf(
  String source,
  String target,
  List<PdfChange> changes, {
  String password = '',
}) =>
    Isolate.run(() => copyPdfSync(source, target, changes, password: password));

/// Throws when the PDF can't be edited: locked, signed, or with bookmarks that two readers
/// understand differently. Without [shape], the bookmarks don't matter.
Future<void> checkEditable(
  String path, {
  List<Object?>? shape,
  String password = '',
}) => Isolate.run(
  () => withFileBytes(path, (bytes) {
    final document = openChangeable(bytes, password);
    if (shape != null && !sameOutlineShape(outlineSnapshot(document), shape)) {
      throw StateError(
        'This PDF outline cannot be edited safely because its readers disagree.',
      );
    }
  }),
);
