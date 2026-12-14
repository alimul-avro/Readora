import 'dart:isolate';
import 'dart:typed_data';

import 'package:pdf_document/pdf_document.dart';

import 'outline_writer.dart';

/// A complete, serializable description of one outline edit.
///
/// Every field is plain data ([Uint8List], [String], [int], `List<int>`,
/// nested `List<Object?>`). It deliberately holds no `State`, `BuildContext`,
/// controller, callback or `Timer`, so it is safe to send to a worker isolate.
class OutlineEditRequest {
  OutlineEditRequest({
    required this.action,
    required this.bytes,
    required this.pageIndex,
    this.path,
    this.title,
    this.siblingCount = 0,
    this.expectedShape,
  });

  /// One of `add`, `rename`, `destination`, `delete`, `up`, `down`.
  final String action;

  /// Source PDF bytes. The writer only ever appends; the input is not mutated.
  final Uint8List bytes;

  /// Zero-based page index the edit refers to (`add` and `destination`).
  ///
  /// The UI works in one-based page numbers and subtracts 1 before building
  /// this request; the PDF layer is zero-based throughout.
  final int pageIndex;

  /// Zero-based path to the bookmark: index in the root list, then in each
  /// parent's children.
  final List<int>? path;

  /// New title for `add` and `rename`.
  final String? title;

  /// Number of siblings of the target, needed to clamp `down`.
  final int siblingCount;

  /// Outline shape (titles + hierarchy) read by the viewer, used to refuse
  /// editing when two PDF readers disagree about the document.
  final List<Object?>? expectedShape;
}

/// What the worker verified in the produced PDF.
class OutlineEditResult {
  const OutlineEditResult({
    required this.bytes,
    required this.title,
    required this.destinationPageIndex,
    required this.childCount,
  });

  /// The new candidate PDF. Still not saved: the caller decides how to save.
  final Uint8List bytes;
  final String title;

  /// Zero-based destination page read back from the produced PDF, or null when
  /// the edited bookmark has no destination.
  final int? destinationPageIndex;

  /// Number of nested bookmarks the edited bookmark ended up with.
  final int childCount;
}

/// Applies one outline edit and verifies it by reopening the produced bytes.
///
/// Pure and isolate-safe: it reads only its argument, writes nothing, and
/// throws plain [ArgumentError]/[RangeError]/[StateError]/[UnsupportedError]
/// with user-readable messages.
OutlineEditResult applyOutlineEdit(OutlineEditRequest request) {
  const actions = {'add', 'rename', 'destination', 'delete', 'up', 'down'};
  if (!actions.contains(request.action)) {
    throw ArgumentError.value(
      request.action,
      'action',
      'Unknown bookmark operation',
    );
  }
  if (request.bytes.isEmpty) {
    throw ArgumentError('The document contains no data.');
  }
  final path = request.path;
  if (request.action != 'add' && (path == null || path.isEmpty)) {
    throw ArgumentError('Select a bookmark first.');
  }
  if (path != null && path.any((index) => index < 0)) {
    throw RangeError('Invalid bookmark path.');
  }
  final title = request.title?.trim();
  if ((request.action == 'add' || request.action == 'rename') &&
      (title == null || title.isEmpty)) {
    throw ArgumentError('A bookmark title is required.');
  }

  final document = PdfDocument.open(request.bytes);
  if (document.cos.isEncrypted) {
    throw UnsupportedError('Editing encrypted PDFs is not supported.');
  }
  if (request.expectedShape != null &&
      !_sameShape(
        _shape(PdfOutline.of(document).items),
        request.expectedShape!,
      )) {
    throw StateError(
      'This PDF outline cannot be edited safely because its readers disagree.',
    );
  }
  if (request.action == 'add' || request.action == 'destination') {
    if (request.pageIndex < 0 || request.pageIndex >= document.pageCount) {
      throw RangeError.range(
        request.pageIndex,
        0,
        document.pageCount - 1,
        'pageIndex',
        'That page is outside this document.',
      );
    }
  }
  if (request.action == 'up' && path!.last == 0) {
    throw RangeError('That bookmark is already first.');
  }
  if (request.action == 'down' && path!.last + 1 >= request.siblingCount) {
    throw RangeError('That bookmark is already last.');
  }

  const writer = OutlineWriter();
  final output = switch (request.action) {
    'add' => writer.addBookmark(
      request.bytes,
      title!,
      request.pageIndex,
      parentPath: path,
    ),
    'rename' => writer.rename(request.bytes, path!, title!),
    'destination' => writer.changeDestination(
      request.bytes,
      path!,
      request.pageIndex,
    ),
    'delete' => writer.delete(request.bytes, path!),
    'up' => writer.moveWithinParent(request.bytes, path!, path.last - 1),
    'down' => writer.moveWithinParent(request.bytes, path!, path.last + 1),
    _ => throw StateError('Unknown bookmark operation.'),
  };

  // Independent read-back of the bytes that will be staged/saved. The writer
  // already compares the full before/after outline snapshot; this adds an
  // explicit destination and identity check on the reopened document.
  final reopened = PdfDocument.open(output);
  final items = PdfOutline.of(reopened).items;
  if (reopened.pageCount != document.pageCount) {
    throw StateError('The page count changed; the edit was rejected.');
  }
  if (request.action == 'add') {
    final parent = _children(items, path);
    if (parent.isEmpty) {
      throw StateError('The new bookmark could not be verified.');
    }
    final added = parent.last;
    if (added.title != title ||
        added.destination?.pageIndex != request.pageIndex) {
      throw StateError('The new bookmark could not be verified.');
    }
    return OutlineEditResult(
      bytes: output,
      title: added.title,
      destinationPageIndex: added.destination?.pageIndex,
      childCount: added.children.length,
    );
  }
  if (request.action == 'delete') {
    return OutlineEditResult(
      bytes: output,
      title: title ?? '',
      destinationPageIndex: null,
      childCount: 0,
    );
  }
  final edited = _itemAt(items, path!);
  if (request.action == 'destination' &&
      edited.destination?.pageIndex != request.pageIndex) {
    throw StateError('The bookmark destination could not be verified.');
  }
  if (request.action == 'rename' && edited.title != title) {
    throw StateError('The bookmark title could not be verified.');
  }
  return OutlineEditResult(
    bytes: output,
    title: edited.title,
    destinationPageIndex: edited.destination?.pageIndex,
    childCount: edited.children.length,
  );
}

/// Reopens candidate PDF bytes in a worker isolate and returns the page count.
///
/// Used to validate a saved document without pulling Flutter state into the
/// isolate message.
int inspectPdfBytes(Uint8List bytes) {
  final document = PdfDocument.open(bytes);
  if (document.pageCount < 1) {
    throw StateError('The saved PDF has no pages.');
  }
  PdfOutline.of(document);
  return document.pageCount;
}

/// Worker entry point for [applyOutlineEdit].
///
/// This function is deliberately top-level: the closure created here can only
/// capture [request]. Creating the closure inside a `State` method would drag
/// that method's shared closure context (including `this` and its `Timer`)
/// into the isolate message, which is exactly the sendability bug this API
/// replaces.
Future<OutlineEditResult> runOutlineEditInIsolate(OutlineEditRequest request) =>
    Isolate.run(() => applyOutlineEdit(request));

/// Worker entry point for [inspectPdfBytes]; same capture-safety rules.
Future<int> inspectPdfBytesInIsolate(Uint8List bytes) =>
    Isolate.run(() => inspectPdfBytes(bytes));

List<List<Object?>> _shape(List<PdfOutlineItem> items) => [
  for (final item in items) <Object?>[item.title, _shape(item.children)],
];

bool _sameShape(Object? left, Object? right) {
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (!_sameShape(left[i], right[i])) return false;
    }
    return true;
  }
  return left == right;
}

List<PdfOutlineItem> _children(List<PdfOutlineItem> root, List<int>? path) {
  var items = root;
  for (final index in path ?? const <int>[]) {
    if (index < 0 || index >= items.length) {
      throw RangeError('Invalid bookmark path.');
    }
    items = items[index].children;
  }
  return items;
}

PdfOutlineItem _itemAt(List<PdfOutlineItem> root, List<int> path) {
  if (path.isEmpty) throw ArgumentError('Select a bookmark first.');
  final siblings = _children(root, path.sublist(0, path.length - 1));
  if (path.last < 0 || path.last >= siblings.length) {
    throw RangeError('Invalid bookmark path.');
  }
  return siblings[path.last];
}
