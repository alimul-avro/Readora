import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';

import 'bookmark_move_engine.dart';
import 'pdf_append.dart';

/// What Readora knows of each bookmark: title, page, fit, parameters, open, bold, italic, colour
/// and the bookmarks below it.
typedef OutlineSnapshot = List<List<Object?>>;

/// Zero-based page that the bookmark at `path` opens, after all steps, and the place on it or null
/// for the whole page.
typedef DestinationEdit = ({List<int> path, int pageIndex, double? top});

/// All pending bookmark changes of a PDF, saved together.
class OutlineChange extends PdfChange {
  const OutlineChange(
    this.steps, [
    this.destinations = const [],
    this.expectedShape,
  ]);

  final List<OutlineStep> steps;
  final List<DestinationEdit> destinations;

  /// The outline that the steps were made for, or null to skip that check.
  final List<Object?>? expectedShape;

  @override
  void apply(PdfDocument document, PdfEditor editor, OutlineSnapshot outline) {
    final shape = expectedShape;
    if (shape != null && !sameOutlineShape(outline, shape)) {
      throw StateError(
        'This PDF outline cannot be edited safely because its readers disagree.',
      );
    }
    final refs = _refTree(document);
    for (final step in steps) {
      switch (step) {
        case OutlineAddStep(:final parentPath, :final pageIndex, :final top):
          final title = _title(step.title);
          _checkPage(document, pageIndex);
          final parent = parentPath.isEmpty ? null : _nodeAt(refs, parentPath);
          final ref = editor.addOutlineItem(
            title,
            destination: top == null
                ? PdfExplicitDestination.fit(pageIndex)
                : PdfExplicitDestination.xyz(pageIndex, top: top),
            parent: parent?.ref,
          );
          (parent?.children ?? refs).add(_RefNode(ref, []));
          _children(outline, parentPath).add([
            title,
            pageIndex,
            top == null ? 'Fit' : 'XYZ',
            top == null ? <double?>[] : <double?>[null, top, null],
            true,
            false,
            false,
            null,
            <List<Object?>>[],
          ]);
        case OutlineRenameStep(:final path):
          final title = _title(step.title);
          editor.setOutlineTitle(_nodeAt(refs, path).ref, title);
          _item(outline, path)[0] = title;
        case OutlineColorStep(:final path, :final color):
          editor.setOutlineStyle(_nodeAt(refs, path).ref, color: color ?? -1);
          _item(outline, path)[7] = color == null
              ? null
              : [
                  for (final shift in const [16, 8, 0])
                    (color >> shift & 0xFF) / 255,
                ];
        case OutlineDeleteStep(:final path):
          final node = _nodeAt(refs, path);
          editor.removeOutlineItem(node.ref);
          _refChildren(refs, _parent(path)).remove(node);
          _children(outline, _parent(path)).removeAt(path.last);
        case OutlineMoveStep():
          _move(editor, refs, outline, step);
      }
    }
    for (final edit in destinations) {
      final top = edit.top;
      _checkPage(document, edit.pageIndex);
      editor.setOutlineDestination(
        _nodeAt(refs, edit.path).ref,
        top == null
            ? PdfExplicitDestination.fit(edit.pageIndex)
            : PdfExplicitDestination.xyz(edit.pageIndex, top: top),
      );
      _item(outline, edit.path)
        ..[1] = edit.pageIndex
        ..[2] = top == null ? 'Fit' : 'XYZ'
        ..[3] = top == null ? <double?>[] : <double?>[null, top, null];
    }
  }
}

void _move(
  PdfEditor editor,
  List<_RefNode> refs,
  OutlineSnapshot outline,
  OutlineMoveStep step,
) {
  final source = step.sourcePath;
  final target = step.targetParentPath ?? const <int>[];
  final index = step.targetIndex;
  final node = _nodeAt(refs, source);
  if (target.isNotEmpty &&
      BookmarkMoveEngine.isSameOrDescendantPath(source, target)) {
    throw ArgumentError(
      'Cannot move a bookmark inside itself or one of its descendants.',
    );
  }
  // The target is looked up before the source is removed, which may shift it.
  final parent = target.isEmpty ? null : _nodeAt(refs, target);
  final siblings = parent?.children ?? refs;
  final snapshots = _children(outline, target);
  _refChildren(refs, _parent(source)).remove(node);
  final moved = _children(outline, _parent(source)).removeAt(source.last);
  if (index < 0 || index > siblings.length) {
    throw RangeError('Invalid destination bookmark index.');
  }
  siblings.insert(index, node);
  snapshots.insert(index, moved);
  editor.moveOutlineItem(node.ref, parent: parent?.ref, index: index);
}

String _title(String title) {
  final result = title.trim();
  if (result.isEmpty) throw ArgumentError('A bookmark title is required.');
  return result;
}

void _checkPage(PdfDocument document, int index) {
  if (index < 0 || index >= document.pageCount) {
    throw RangeError.range(
      index,
      0,
      document.pageCount - 1,
      'pageIndex',
      'That page is outside this document.',
    );
  }
}

List<int> _parent(List<int> path) => path.sublist(0, path.length - 1);

class _RefNode {
  _RefNode(this.ref, this.children);

  final CosReference ref;
  final List<_RefNode> children;
}

List<_RefNode> _refTree(PdfDocument document) {
  final root = document.cos.resolve(document.catalog['Outlines']);
  final seen = <int>{};
  List<_RefNode> walk(CosDictionary parent) {
    final result = <_RefNode>[];
    var next = parent['First'];
    while (next is CosReference) {
      if (!seen.add(next.objectNumber)) {
        throw StateError('Invalid PDF outline.');
      }
      final item = document.cos.resolve(next);
      if (item is! CosDictionary) {
        throw StateError('Invalid PDF outline item.');
      }
      result.add(_RefNode(next, walk(item)));
      next = item['Next'];
    }
    return result;
  }

  return root is CosDictionary ? walk(root) : [];
}

List<_RefNode> _refChildren(List<_RefNode> root, List<int> path) {
  var items = root;
  for (final index in path) {
    if (index < 0 || index >= items.length) {
      throw RangeError('Invalid bookmark path.');
    }
    items = items[index].children;
  }
  return items;
}

_RefNode _nodeAt(List<_RefNode> root, List<int> path) {
  if (path.isEmpty) throw ArgumentError('A bookmark path is required.');
  final siblings = _refChildren(root, _parent(path));
  if (path.last < 0 || path.last >= siblings.length) {
    throw RangeError('Invalid bookmark path.');
  }
  return siblings[path.last];
}

/// The colour of a bookmark such as 0xFF0000, or null for the usual one.
int? outlineColor(List<Object?> item) => switch (item[7]) {
  [final double red, final double green, final double blue] =>
    (red * 255).round().clamp(0, 255) << 16 |
        (green * 255).round().clamp(0, 255) << 8 |
        (blue * 255).round().clamp(0, 255),
  _ => null,
};

/// The colour of each bookmark and of those below it: `[[colour, children], …]`.
List<Object?> outlineColors(OutlineSnapshot outline) => [
  for (final item in outline)
    [outlineColor(item), outlineColors(item[8]! as OutlineSnapshot)],
];

OutlineSnapshot outlineSnapshot(PdfDocument document) =>
    _snapshot(PdfOutline.of(document).items);

OutlineSnapshot _snapshot(List<PdfOutlineItem> items) => [
  for (final item in items)
    <Object?>[
      item.title,
      item.destination?.pageIndex,
      item.destination?.fit,
      item.destination?.params.toList(),
      item.open,
      item.bold,
      item.italic,
      item.color?.toList(),
      _snapshot(item.children),
    ],
];

OutlineSnapshot _children(OutlineSnapshot root, List<int> path) {
  var items = root;
  for (final index in path) {
    if (index < 0 || index >= items.length) {
      throw RangeError('Invalid bookmark path.');
    }
    items = items[index][8] as OutlineSnapshot;
  }
  return items;
}

List<Object?> _item(OutlineSnapshot root, List<int> path) {
  final siblings = _children(root, _parent(path));
  if (path.last < 0 || path.last >= siblings.length) {
    throw RangeError('Invalid bookmark path.');
  }
  return siblings[path.last];
}

bool sameOutlineSnapshot(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!sameOutlineSnapshot(a[i], b[i])) return false;
    }
    return true;
  }
  // A colour is not stored with all its digits.
  if (a is double && b is double) return (a - b).abs() < 1e-3;
  return a == b;
}

/// Whether the titles and the nesting are those of [shape], as read by the viewer:
/// `[[title, children], …]`.
bool sameOutlineShape(OutlineSnapshot outline, List<Object?> shape) {
  if (outline.length != shape.length) return false;
  for (var i = 0; i < outline.length; i++) {
    final other = shape[i]! as List<Object?>;
    if (outline[i][0] != other[0] ||
        !sameOutlineShape(
          outline[i][8] as OutlineSnapshot,
          other[1]! as List<Object?>,
        )) {
      return false;
    }
  }
  return true;
}

/// [input] with the changes, in memory. Files are changed with [appendToPdf].
Uint8List applyOutlineSteps(
  Uint8List input,
  List<OutlineStep> steps, [
  List<DestinationEdit> destinations = const [],
]) {
  final tail = buildPdfTail(input, [OutlineChange(steps, destinations)]);
  final output = Uint8List(input.length + tail.bytes.length)
    ..setAll(0, input)
    ..setAll(input.length, tail.bytes);
  verifyPdfTail(output, tail);
  return output;
}
