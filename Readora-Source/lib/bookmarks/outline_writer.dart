import 'dart:typed_data';

import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';

import 'bookmark_move_engine.dart';

/// Produces candidate PDF bytes only. It never modifies the source file.
/// Saving and conflict detection are intentionally not implemented here.
class OutlineWriter {
  const OutlineWriter();

  Uint8List addRootBookmark(Uint8List input, String title, int pageIndex) =>
      addBookmark(input, title, pageIndex);

  Uint8List addBookmark(
    Uint8List input,
    String title,
    int pageIndex, {
    List<int>? parentPath,
  }) {
    final label = _title(title);
    late List<PdfOutlineItem> previous;
    final expected = _snapshot(PdfOutline.of(PdfDocument.open(input)).items);
    _snapshotChildren(expected, parentPath).add([
      label,
      pageIndex,
      'Fit',
      <double?>[],
      true,
      false,
      false,
      null,
      <List<Object?>>[],
    ]);
    return _edit(
      input,
      (doc, editor) {
        previous = _childrenAt(doc, parentPath);
        _page(doc, pageIndex);
        final parent = parentPath == null ? null : _reference(doc, parentPath);
        editor.addOutlineItem(label, pageIndex: pageIndex, parent: parent);
      },
      (doc) {
        final items = _childrenAt(doc, parentPath);
        if (items.length != previous.length + 1 ||
            !_sameTree(previous, items.take(previous.length).toList()) ||
            items.last.title != label ||
            items.last.destination?.pageIndex != pageIndex) {
          throw StateError('New bookmark could not be verified.');
        }
      },
      expected: expected,
    );
  }

  Uint8List rename(Uint8List input, List<int> path, String title) {
    final label = _title(title);
    final expected = _snapshot(PdfOutline.of(PdfDocument.open(input)).items);
    _snapshotItem(expected, path)[0] = label;
    return _edit(
      input,
      (doc, editor) {
        editor.setOutlineTitle(_reference(doc, path), label);
      },
      (doc) {
        if (_itemAt(doc, path).title != label) {
          throw StateError('Bookmark rename could not be verified.');
        }
      },
      expected: expected,
    );
  }

  Uint8List changeDestination(Uint8List input, List<int> path, int pageIndex) {
    final expected = _snapshot(PdfOutline.of(PdfDocument.open(input)).items);
    final item = _snapshotItem(expected, path);
    item[1] = pageIndex;
    item[2] = 'Fit';
    item[3] = <double?>[];
    return _edit(
      input,
      (doc, editor) {
        _page(doc, pageIndex);
        editor.setOutlineDestination(
          _reference(doc, path),
          PdfExplicitDestination.fit(pageIndex),
        );
      },
      (doc) {
        if (_itemAt(doc, path).destination?.pageIndex != pageIndex) {
          throw StateError('Bookmark destination could not be verified.');
        }
      },
      expected: expected,
    );
  }

  Uint8List delete(Uint8List input, List<int> path) {
    if (path.isEmpty) throw ArgumentError('A bookmark path is required.');
    late int previousLength;
    final expected = _snapshot(PdfOutline.of(PdfDocument.open(input)).items);
    final siblings = _snapshotChildren(
      expected,
      path.sublist(0, path.length - 1),
    );
    if (path.last < 0 || path.last >= siblings.length) {
      throw RangeError('Invalid bookmark path.');
    }
    siblings.removeAt(path.last);
    return _edit(
      input,
      (doc, editor) {
        previousLength = _childrenAt(
          doc,
          path.sublist(0, path.length - 1),
        ).length;
        editor.removeOutlineItem(_reference(doc, path));
      },
      (doc) {
        if (_childrenAt(doc, path.sublist(0, path.length - 1)).length !=
            previousLength - 1) {
          throw StateError('Bookmark deletion could not be verified.');
        }
      },
      expected: expected,
    );
  }

  Uint8List moveWithinParent(Uint8List input, List<int> path, int newIndex) {
    if (path.isEmpty) throw ArgumentError('A bookmark path is required.');
    final parentPath = path.sublist(0, path.length - 1);
    late List<String> expectedTitles;
    final expected = _snapshot(PdfOutline.of(PdfDocument.open(input)).items);
    final snapshotSiblings = _snapshotChildren(expected, parentPath);
    if (path.last < 0 ||
        path.last >= snapshotSiblings.length ||
        newIndex < 0 ||
        newIndex >= snapshotSiblings.length) {
      throw RangeError('Invalid bookmark position.');
    }
    snapshotSiblings.insert(newIndex, snapshotSiblings.removeAt(path.last));
    return _edit(
      input,
      (doc, editor) {
        final siblings = _childrenAt(doc, parentPath);
        if (path.last < 0 ||
            path.last >= siblings.length ||
            newIndex < 0 ||
            newIndex >= siblings.length) {
          throw RangeError('Invalid bookmark position.');
        }
        expectedTitles = siblings.map((item) => item.title).toList();
        final title = expectedTitles.removeAt(path.last);
        expectedTitles.insert(newIndex, title);
        final item = _reference(doc, path);
        final parent = parentPath.isEmpty ? null : _reference(doc, parentPath);
        editor.moveOutlineItem(item, parent: parent, index: newIndex);
      },
      (doc) {
        final actual = _childrenAt(
          doc,
          parentPath,
        ).map((item) => item.title).toList();
        if (actual.length != expectedTitles.length) {
          throw StateError('Bookmark move could not be verified.');
        }
        for (var i = 0; i < expectedTitles.length; i++) {
          if (actual[i] != expectedTitles[i]) {
            throw StateError('Bookmark move could not be verified.');
          }
        }
      },
      expected: expected,
    );
  }

  /// Moves a single bookmark (with its entire subtree) to [targetParentPath]
  /// (`null` or empty = root) at post-removal index [targetIndex].
  Uint8List moveItem(
    Uint8List input,
    List<int> sourcePath, {
    List<int>? targetParentPath,
    required int targetIndex,
  }) => moveItemsBatch(input, [
    OutlineMoveStep(
      sourcePath: sourcePath,
      targetParentPath: targetParentPath,
      targetIndex: targetIndex,
    ),
  ]);

  /// Applies an ordered batch of hierarchical bookmark moves inside a single
  /// incremental PDF update and verifies the resulting outline snapshot.
  Uint8List moveItemsBatch(Uint8List input, List<OutlineMoveStep> steps) {
    if (steps.isEmpty) return input;
    final expected = _snapshot(PdfOutline.of(PdfDocument.open(input)).items);

    for (final step in steps) {
      if (step.sourcePath.isEmpty) {
        throw ArgumentError('A source bookmark path is required.');
      }
      final targetParent = step.targetParentPath;
      if (targetParent != null &&
          targetParent.isNotEmpty &&
          BookmarkMoveEngine.isSameOrDescendantPath(
            step.sourcePath,
            targetParent,
          )) {
        throw ArgumentError(
          'Cannot move a bookmark inside itself or one of its descendants.',
        );
      }
      final sourceParent = step.sourcePath.sublist(
        0,
        step.sourcePath.length - 1,
      );
      final sourceSiblings = _snapshotChildren(expected, sourceParent);
      if (step.sourcePath.last < 0 ||
          step.sourcePath.last >= sourceSiblings.length) {
        throw RangeError('Invalid source bookmark path.');
      }
      // Capture target list reference BEFORE removing source so ancestor index
      // shifts cannot invalidate the reference.
      final targetSiblings = _snapshotChildren(expected, targetParent);
      final moved = sourceSiblings.removeAt(step.sourcePath.last);
      if (step.targetIndex < 0 || step.targetIndex > targetSiblings.length) {
        throw RangeError('Invalid destination bookmark index.');
      }
      targetSiblings.insert(step.targetIndex, moved);
    }

    return _edit(
      input,
      (doc, editor) {
        final refTree = _buildRefTree(doc);
        for (final step in steps) {
          final sourceParent = step.sourcePath.sublist(
            0,
            step.sourcePath.length - 1,
          );
          final sourceSiblings = _refChildrenAt(refTree, sourceParent);
          if (step.sourcePath.last < 0 ||
              step.sourcePath.last >= sourceSiblings.length) {
            throw RangeError('Invalid source bookmark path.');
          }
          final targetParent = step.targetParentPath;
          final targetParentNode =
              (targetParent == null || targetParent.isEmpty)
              ? null
              : _refNodeAt(refTree, targetParent);
          final targetSiblings = targetParentNode == null
              ? refTree
              : targetParentNode.children;

          final itemNode = sourceSiblings.removeAt(step.sourcePath.last);
          if (step.targetIndex < 0 ||
              step.targetIndex > targetSiblings.length) {
            throw RangeError('Invalid destination bookmark index.');
          }
          targetSiblings.insert(step.targetIndex, itemNode);
          editor.moveOutlineItem(
            itemNode.ref,
            parent: targetParentNode?.ref,
            index: step.targetIndex,
          );
        }
      },
      (_) {},
      expected: expected,
    );
  }

  List<_CosOutlineRefNode> _buildRefTree(PdfDocument doc) {
    final root = doc.cos.resolve(doc.catalog['Outlines']);
    if (root is! CosDictionary) {
      throw StateError('The PDF has no editable outline.');
    }
    List<_CosOutlineRefNode> walk(CosDictionary parent) {
      final result = <_CosOutlineRefNode>[];
      var next = parent['First'];
      final seen = <String>{};
      while (next is CosReference && seen.add(next.toString())) {
        final resolved = doc.cos.resolve(next);
        if (resolved is! CosDictionary) {
          throw StateError('Invalid PDF outline item.');
        }
        result.add(_CosOutlineRefNode(next, walk(resolved)));
        next = resolved['Next'];
      }
      return result;
    }

    return walk(root);
  }

  List<_CosOutlineRefNode> _refChildrenAt(
    List<_CosOutlineRefNode> root,
    List<int>? path,
  ) {
    var items = root;
    for (final index in path ?? const <int>[]) {
      if (index < 0 || index >= items.length) {
        throw RangeError('Invalid bookmark path.');
      }
      items = items[index].children;
    }
    return items;
  }

  _CosOutlineRefNode _refNodeAt(List<_CosOutlineRefNode> root, List<int> path) {
    if (path.isEmpty) throw ArgumentError('A bookmark path is required.');
    final siblings = _refChildrenAt(root, path.sublist(0, path.length - 1));
    if (path.last < 0 || path.last >= siblings.length) {
      throw RangeError('Invalid bookmark path.');
    }
    return siblings[path.last];
  }

  List<List<Object?>> _snapshot(List<PdfOutlineItem> items) => items
      .map(
        (item) => <Object?>[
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
      )
      .toList();

  List<List<Object?>> _snapshotChildren(
    List<List<Object?>> root,
    List<int>? path,
  ) {
    var items = root;
    for (final index in path ?? <int>[]) {
      if (index < 0 || index >= items.length) {
        throw RangeError('Invalid bookmark path.');
      }
      items = items[index][8] as List<List<Object?>>;
    }
    return items;
  }

  List<Object?> _snapshotItem(List<List<Object?>> root, List<int> path) {
    if (path.isEmpty) throw ArgumentError('A bookmark path is required.');
    final siblings = _snapshotChildren(root, path.sublist(0, path.length - 1));
    if (path.last < 0 || path.last >= siblings.length) {
      throw RangeError('Invalid bookmark path.');
    }
    return siblings[path.last];
  }

  bool _sameSnapshot(Object? a, Object? b) {
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_sameSnapshot(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  bool _sameTree(List<PdfOutlineItem> left, List<PdfOutlineItem> right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      final a = left[i];
      final b = right[i];
      if (a.title != b.title ||
          a.destination?.pageIndex != b.destination?.pageIndex ||
          a.destination?.fit != b.destination?.fit ||
          !_sameValues(a.destination?.params, b.destination?.params) ||
          !_sameTree(a.children, b.children)) {
        return false;
      }
    }
    return true;
  }

  bool _sameValues(List<double?>? left, List<double?>? right) {
    if (left == null || right == null) return left == right;
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  String _title(String title) {
    final result = title.trim();
    if (result.isEmpty) throw ArgumentError('A bookmark title is required.');
    return result;
  }

  void _page(PdfDocument document, int index) {
    if (index < 0 || index >= document.pageCount) {
      throw RangeError.index(index, document.pages, 'pageIndex');
    }
  }

  List<PdfOutlineItem> _childrenAt(PdfDocument doc, List<int>? path) {
    var items = PdfOutline.of(doc).items;
    for (final index in path ?? <int>[]) {
      if (index < 0 || index >= items.length) {
        throw RangeError('Invalid bookmark path.');
      }
      items = items[index].children;
    }
    return items;
  }

  PdfOutlineItem _itemAt(PdfDocument doc, List<int> path) {
    if (path.isEmpty) throw ArgumentError('A bookmark path is required.');
    final siblings = _childrenAt(doc, path.sublist(0, path.length - 1));
    if (path.last < 0 || path.last >= siblings.length) {
      throw RangeError('Invalid bookmark path.');
    }
    return siblings[path.last];
  }

  CosReference _reference(PdfDocument doc, List<int> path) {
    if (path.isEmpty) throw ArgumentError('A bookmark path is required.');
    final root = doc.cos.resolve(doc.catalog['Outlines']);
    if (root is! CosDictionary) {
      throw StateError('The PDF has no editable outline.');
    }
    CosDictionary parent = root;
    CosReference? current;
    for (final index in path) {
      if (index < 0) throw RangeError('Invalid bookmark path.');
      var next = parent['First'];
      final seen = <String>{};
      for (var i = 0; i <= index; i++) {
        if (next is! CosReference || !seen.add(next.toString())) {
          throw StateError('Unsupported or invalid PDF outline.');
        }
        current = next;
        final resolved = doc.cos.resolve(current);
        if (resolved is! CosDictionary) {
          throw StateError('Invalid PDF outline item.');
        }
        parent = resolved;
        next = parent['Next'];
      }
    }
    return current!;
  }

  Uint8List _edit(
    Uint8List input,
    void Function(PdfDocument, PdfEditor) apply,
    void Function(PdfDocument) verify, {
    required List<List<Object?>> expected,
  }) {
    final before = PdfDocument.open(input);
    if (before.cos.isEncrypted) {
      throw UnsupportedError('Editing encrypted PDFs is not supported.');
    }
    if (PdfSignature.of(before).isNotEmpty) {
      throw UnsupportedError('Editing signed PDFs is not supported.');
    }
    final pageCount = before.pageCount;
    final editor = PdfEditor(before);
    apply(before, editor);
    final output = editor.save();
    if (output.length <= input.length) {
      throw StateError('The PDF update was not appended.');
    }
    for (var i = 0; i < input.length; i++) {
      if (input[i] != output[i]) {
        throw StateError('Original PDF bytes were changed.');
      }
    }
    final after = PdfDocument.open(output);
    if (after.pageCount != pageCount) {
      throw StateError('The page count changed.');
    }
    verify(after);
    if (!_sameSnapshot(expected, _snapshot(PdfOutline.of(after).items))) {
      throw StateError('Bookmark preservation could not be verified.');
    }
    return output;
  }
}

class _CosOutlineRefNode {
  _CosOutlineRefNode(this.ref, this.children);

  final CosReference ref;
  final List<_CosOutlineRefNode> children;
}
