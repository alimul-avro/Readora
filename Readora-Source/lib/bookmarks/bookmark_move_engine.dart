/// Pure, immutable, isolate-safe hierarchical bookmark move engine.
///
/// Operates exclusively on stable bookmark IDs rather than visible row indices,
/// validates every structural move against cycles/invalid targets before
/// producing a new tree, and emits exact [OutlineMoveStep] records that replay
/// 1-to-1 through [OutlineWriter] into the PDF-native outline.
library;

/// One change of the PDF outline. Paths are zero-based and count after all earlier steps.
sealed class OutlineStep {
  const OutlineStep();
}

/// Adds a bookmark as the last child of [parentPath], or at the top level when it is empty.
class OutlineAddStep extends OutlineStep {
  const OutlineAddStep(this.parentPath, this.title, this.pageIndex, [this.top]);

  final List<int> parentPath;
  final String title;
  final int pageIndex;

  /// How far up on the page it opens, in points. Null for the whole page.
  final double? top;
}

class OutlineRenameStep extends OutlineStep {
  const OutlineRenameStep(this.path, this.title);

  final List<int> path;
  final String title;
}

/// Gives a bookmark a colour such as 0xFF0000, or its usual one.
class OutlineColorStep extends OutlineStep {
  const OutlineColorStep(this.path, this.color);

  final List<int> path;
  final int? color;
}

/// Removes a bookmark with everything below it.
class OutlineDeleteStep extends OutlineStep {
  const OutlineDeleteStep(this.path);

  final List<int> path;
}

/// One atomic PDF-native outline move step in zero-based outline paths.
///
/// [sourcePath] and [targetParentPath] are resolved **before** removing the
/// source node; [targetIndex] is the **post-removal** insertion index among
/// the target parent's children, matching `PdfEditor.moveOutlineItem`.
class OutlineMoveStep extends OutlineStep {
  const OutlineMoveStep({
    required this.sourcePath,
    required this.targetParentPath,
    required this.targetIndex,
  });

  final List<int> sourcePath;

  /// `null` or empty indicates the PDF outline root (top level).
  final List<int>? targetParentPath;

  /// Post-removal zero-based index inside the destination parent's children.
  final int targetIndex;

  Map<String, Object?> toMap() => {
    'sourcePath': sourcePath,
    'targetParentPath': targetParentPath,
    'targetIndex': targetIndex,
  };

  factory OutlineMoveStep.fromMap(Map<String, Object?> map) => OutlineMoveStep(
    sourcePath: (map['sourcePath'] as List).cast<int>(),
    targetParentPath: (map['targetParentPath'] as List?)?.cast<int>(),
    targetIndex: map['targetIndex'] as int,
  );
}

/// Visual and structural drop position relative to a target bookmark row.
enum BookmarkDropPosition {
  /// Insert immediately before target at target's hierarchy level.
  before,

  /// Insert immediately after target (after its entire subtree) at target's
  /// hierarchy level.
  after,

  /// Nest as a child of target (appended as target's last child).
  into,

  /// Unnest and place at root level immediately before target's top-level
  /// ancestor.
  rootBefore,

  /// Unnest and place at root level immediately after target's top-level
  /// ancestor.
  rootAfter,
}

/// Immutable bookmark tree node carrying a stable [id] that never changes when
/// the bookmark is reordered, reparented, unnested, or retargeted.
class BookmarkMoveNode<T> {
  BookmarkMoveNode({
    required this.id,
    required this.title,
    required this.payload,
    this.color,
    List<BookmarkMoveNode<T>> children = const [],
  }) : children = List<BookmarkMoveNode<T>>.unmodifiable(children);

  final String id;
  final String title;
  final T payload;

  /// Such as 0xFF0000. Null for the usual colour.
  final int? color;
  final List<BookmarkMoveNode<T>> children;

  /// Total number of descendants below this node (all depths).
  int get descendantCount {
    var total = children.length;
    for (final child in children) {
      total += child.descendantCount;
    }
    return total;
  }

  BookmarkMoveNode<T> copyWith({
    String? id,
    String? title,
    T? payload,
    List<BookmarkMoveNode<T>>? children,
  }) => BookmarkMoveNode<T>(
    id: id ?? this.id,
    title: title ?? this.title,
    payload: payload ?? this.payload,
    color: color,
    children: children ?? this.children,
  );

  BookmarkMoveNode<T> withColor(int? color) => BookmarkMoveNode<T>(
    id: id,
    title: title,
    payload: payload,
    color: color,
    children: children,
  );
}

/// Result of validating a proposed structural bookmark move.
class BookmarkMoveValidation {
  const BookmarkMoveValidation.valid({this.isNoOp = false})
    : isValid = true,
      reason = null;

  const BookmarkMoveValidation.invalid(this.reason)
    : isValid = false,
      isNoOp = false;

  final bool isValid;
  final bool isNoOp;
  final String? reason;
}

/// Result of a validated, atomic bookmark hierarchy transformation.
class BookmarkMoveResult<T> {
  const BookmarkMoveResult({
    required this.roots,
    required this.steps,
    required this.pathsById,
    this.autoExpandParentId,
    this.changed = true,
  });

  /// The new immutable outline tree.
  final List<BookmarkMoveNode<T>> roots;

  /// Ordered PDF-native move steps to replay in [OutlineWriter].
  final List<OutlineMoveStep> steps;

  /// Post-move zero-based path for every bookmark ID in [roots].
  final Map<String, List<int>> pathsById;

  /// Non-null when a bookmark was nested into a parent so the UI can expand it.
  final String? autoExpandParentId;

  /// `false` when the requested move was a valid no-op.
  final bool changed;
}

/// Deterministic drop-zone hit-testing helper based on pointer geometry.
abstract final class BookmarkDropHitTest {
  /// Resolves the drop position within a bookmark row of height [rowHeight].
  ///
  /// * Top 28%: [BookmarkDropPosition.before] (or [BookmarkDropPosition.rootBefore]
  ///   when dragging a nested row to the left root gutter).
  /// * Middle 44%: [BookmarkDropPosition.into] (nest under target).
  /// * Bottom 28%: [BookmarkDropPosition.after] (or [BookmarkDropPosition.rootAfter]
  ///   when dragging a nested row to the left root gutter).
  static BookmarkDropPosition resolve({
    required double localY,
    required double rowHeight,
    required double localX,
    required int targetDepth,
    double rootGutterWidth = 24.0,
    bool allowRootGutter = true,
  }) {
    final safeHeight = rowHeight <= 0 ? 40.0 : rowHeight;
    final ratio = (localY / safeHeight).clamp(0.0, 1.0);
    final inRootGutter =
        allowRootGutter && targetDepth > 0 && localX <= rootGutterWidth;

    if (ratio < 0.28) {
      return inRootGutter
          ? BookmarkDropPosition.rootBefore
          : BookmarkDropPosition.before;
    }
    if (ratio > 0.72) {
      return inRootGutter
          ? BookmarkDropPosition.rootAfter
          : BookmarkDropPosition.after;
    }
    return BookmarkDropPosition.into;
  }
}

/// Pure, immutable bookmark hierarchy transformation and validation engine.
abstract final class BookmarkMoveEngine {
  /// Indexes every node ID in [roots] to its zero-based outline path.
  static Map<String, List<int>> indexPaths<T>(List<BookmarkMoveNode<T>> roots) {
    final result = <String, List<int>>{};
    void walk(List<BookmarkMoveNode<T>> nodes, List<int> prefix) {
      for (var i = 0; i < nodes.length; i++) {
        final path = List<int>.unmodifiable([...prefix, i]);
        result[nodes[i].id] = path;
        if (nodes[i].children.isNotEmpty) {
          walk(nodes[i].children, path);
        }
      }
    }

    walk(roots, const []);
    return result;
  }

  /// Counts total nodes across all levels of [roots].
  /// A new tree with [node] as the last child of [parentPath], or at the top level.
  static List<BookmarkMoveNode<T>> add<T>(
    List<BookmarkMoveNode<T>> roots,
    List<int> parentPath,
    BookmarkMoveNode<T> node,
  ) => parentPath.isEmpty
      ? List<BookmarkMoveNode<T>>.unmodifiable([...roots, node])
      : _insertChildAt(
          roots,
          parentPath,
          _nodeAt(roots, parentPath).children.length,
          node,
        );

  /// A new tree without the bookmark at [path] and everything below it.
  static List<BookmarkMoveNode<T>> remove<T>(
    List<BookmarkMoveNode<T>> roots,
    List<int> path,
  ) {
    _nodeAt(roots, path);
    return _removeAt(roots, path);
  }

  /// A new tree where the bookmark at [path] is [change]d.
  static List<BookmarkMoveNode<T>> update<T>(
    List<BookmarkMoveNode<T>> roots,
    List<int> path,
    BookmarkMoveNode<T> Function(BookmarkMoveNode<T> node) change,
  ) {
    final next = List<BookmarkMoveNode<T>>.of(roots);
    final node = _nodeAt(roots, path.sublist(0, 1));
    next[path.first] = path.length == 1
        ? change(node)
        : node.copyWith(
            children: update(node.children, path.sublist(1), change),
          );
    return List<BookmarkMoveNode<T>>.unmodifiable(next);
  }

  static int countNodes<T>(List<BookmarkMoveNode<T>> roots) {
    var total = 0;
    for (final node in roots) {
      total += 1 + node.descendantCount;
    }
    return total;
  }

  /// Returns `true` if [candidateDescendant] is inside [ancestor]'s subtree
  /// (or equals [ancestor]).
  static bool isSameOrDescendantPath(
    List<int> ancestor,
    List<int> candidateDescendant,
  ) {
    if (candidateDescendant.length < ancestor.length) return false;
    for (var i = 0; i < ancestor.length; i++) {
      if (ancestor[i] != candidateDescendant[i]) return false;
    }
    return true;
  }

  /// Normalizes a multi-bookmark selection:
  /// * Keeps only IDs present in [roots].
  /// * Orders them in document pre-order (preserving relative order).
  /// * Prunes descendants whose ancestor is already selected so moving a parent
  ///   never duplicates or detaches its selected children.
  static List<String> normalizeSelection<T>(
    List<BookmarkMoveNode<T>> roots,
    Iterable<String> selectedIds,
  ) {
    final wanted = selectedIds.toSet();
    if (wanted.isEmpty) return const [];
    final ordered = <String>[];

    void walk(List<BookmarkMoveNode<T>> nodes, bool ancestorSelected) {
      for (final node in nodes) {
        final selected = wanted.contains(node.id);
        if (selected && !ancestorSelected) {
          ordered.add(node.id);
        }
        if (node.children.isNotEmpty) {
          walk(node.children, ancestorSelected || selected);
        }
      }
    }

    walk(roots, false);
    return ordered;
  }

  /// Validates moving [sourceId] relative to [targetId] at [position].
  static BookmarkMoveValidation validateMove<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
    String targetId,
    BookmarkDropPosition position,
  ) {
    final paths = indexPaths(roots);
    final sourcePath = paths[sourceId];
    if (sourcePath == null) {
      return const BookmarkMoveValidation.invalid(
        'The source bookmark no longer exists.',
      );
    }
    final targetPath = paths[targetId];
    if (targetPath == null) {
      return const BookmarkMoveValidation.invalid(
        'The target bookmark no longer exists.',
      );
    }
    if (sourceId == targetId) {
      return const BookmarkMoveValidation.invalid(
        'A bookmark cannot be moved onto itself.',
      );
    }
    if (isSameOrDescendantPath(sourcePath, targetPath)) {
      return const BookmarkMoveValidation.invalid(
        'A bookmark cannot be moved inside one of its own nested bookmarks.',
      );
    }

    final resolved = _resolveDestination(
      roots,
      sourcePath,
      targetPath,
      position,
    );
    return _validateResolved(
      roots,
      sourcePath,
      resolved.targetParentPath,
      resolved.targetIndex,
    );
  }

  /// Validates moving [sourceId] to root index [rootIndex].
  static BookmarkMoveValidation validateMoveToRoot<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
    int rootIndex,
  ) => validateMoveToSiblingIndex(roots, sourceId, null, rootIndex);

  /// Validates moving [sourceId] to [index] under [targetParentId] (`null` = root).
  static BookmarkMoveValidation validateMoveToSiblingIndex<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
    String? targetParentId,
    int index,
  ) {
    final paths = indexPaths(roots);
    final sourcePath = paths[sourceId];
    if (sourcePath == null) {
      return const BookmarkMoveValidation.invalid(
        'The source bookmark no longer exists.',
      );
    }
    List<int>? parentPath;
    if (targetParentId != null) {
      parentPath = paths[targetParentId];
      if (parentPath == null) {
        return const BookmarkMoveValidation.invalid(
          'The destination parent bookmark no longer exists.',
        );
      }
      if (isSameOrDescendantPath(sourcePath, parentPath)) {
        return const BookmarkMoveValidation.invalid(
          'A bookmark cannot be moved inside itself or its descendants.',
        );
      }
    }
    return _validateResolved(roots, sourcePath, parentPath, index);
  }

  /// Validates moving a multi-bookmark selection [sourceIds] relative to
  /// [targetId] at [position].
  static BookmarkMoveValidation validateMultiMove<T>(
    List<BookmarkMoveNode<T>> roots,
    List<String> sourceIds,
    String targetId,
    BookmarkDropPosition position,
  ) {
    final normalized = normalizeSelection(roots, sourceIds);
    if (normalized.isEmpty) {
      return const BookmarkMoveValidation.invalid('No bookmarks selected.');
    }
    final paths = indexPaths(roots);
    final targetPath = paths[targetId];
    if (targetPath == null) {
      return const BookmarkMoveValidation.invalid(
        'The target bookmark no longer exists.',
      );
    }
    for (final id in normalized) {
      final sourcePath = paths[id]!;
      if (id == targetId) {
        return const BookmarkMoveValidation.invalid(
          'Cannot drop selected bookmarks onto themselves.',
        );
      }
      if (isSameOrDescendantPath(sourcePath, targetPath)) {
        return const BookmarkMoveValidation.invalid(
          'Cannot move a bookmark inside one of its own descendants.',
        );
      }
    }
    if (normalized.length == 1) {
      return validateMove(roots, normalized.first, targetId, position);
    }
    return const BookmarkMoveValidation.valid();
  }

  /// Moves [sourceId] immediately before [targetId] at [targetId]'s level.
  static BookmarkMoveResult<T> moveBefore<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
    String targetId,
  ) => move(roots, sourceId, targetId, BookmarkDropPosition.before);

  /// Moves [sourceId] immediately after [targetId] (after its subtree) at
  /// [targetId]'s level.
  static BookmarkMoveResult<T> moveAfter<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
    String targetId,
  ) => move(roots, sourceId, targetId, BookmarkDropPosition.after);

  /// Nests [sourceId] under [parentId] (appended by default or at [index]).
  static BookmarkMoveResult<T> moveInto<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
    String parentId, {
    int? index,
  }) {
    if (index == null) {
      return move(roots, sourceId, parentId, BookmarkDropPosition.into);
    }
    return moveToSiblingIndex(roots, sourceId, parentId, index);
  }

  /// Moves [sourceId] to top-level position [rootIndex].
  static BookmarkMoveResult<T> moveToRoot<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
    int rootIndex,
  ) => moveToSiblingIndex(roots, sourceId, null, rootIndex);

  /// Moves [sourceId] under [targetParentId] (`null` = root) at post-removal
  /// sibling index [index].
  static BookmarkMoveResult<T> moveToSiblingIndex<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
    String? targetParentId,
    int index,
  ) {
    final validation = validateMoveToSiblingIndex(
      roots,
      sourceId,
      targetParentId,
      index,
    );
    if (!validation.isValid) {
      throw StateError(validation.reason ?? 'Invalid bookmark move.');
    }
    if (validation.isNoOp) {
      return BookmarkMoveResult<T>(
        roots: roots,
        steps: const [],
        pathsById: indexPaths(roots),
        changed: false,
      );
    }
    final paths = indexPaths(roots);
    final sourcePath = paths[sourceId]!;
    final parentPath = targetParentId == null ? null : paths[targetParentId]!;
    return _executeSingleMove(
      roots,
      sourcePath: sourcePath,
      targetParentPath: parentPath,
      targetIndex: index,
      autoExpandParentId: targetParentId,
    );
  }

  /// Moves [sourceId] relative to [targetId] using [position].
  static BookmarkMoveResult<T> move<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
    String targetId,
    BookmarkDropPosition position,
  ) {
    final validation = validateMove(roots, sourceId, targetId, position);
    if (!validation.isValid) {
      throw StateError(validation.reason ?? 'Invalid bookmark move.');
    }
    if (validation.isNoOp) {
      return BookmarkMoveResult<T>(
        roots: roots,
        steps: const [],
        pathsById: indexPaths(roots),
        changed: false,
      );
    }
    final paths = indexPaths(roots);
    final sourcePath = paths[sourceId]!;
    final targetPath = paths[targetId]!;
    final resolved = _resolveDestination(
      roots,
      sourcePath,
      targetPath,
      position,
    );
    return _executeSingleMove(
      roots,
      sourcePath: sourcePath,
      targetParentPath: resolved.targetParentPath,
      targetIndex: resolved.targetIndex,
      autoExpandParentId: position == BookmarkDropPosition.into
          ? targetId
          : null,
    );
  }

  /// Moves one or more bookmarks atomically while preserving their relative
  /// order and all descendants, pruning any selected descendants whose ancestor
  /// is already included.
  static BookmarkMoveResult<T> moveMultiple<T>(
    List<BookmarkMoveNode<T>> roots,
    List<String> sourceIds,
    String targetId,
    BookmarkDropPosition position,
  ) {
    final validation = validateMultiMove(roots, sourceIds, targetId, position);
    if (!validation.isValid) {
      throw StateError(validation.reason ?? 'Invalid bookmark move.');
    }
    final normalized = normalizeSelection(roots, sourceIds);
    if (normalized.length == 1) {
      return move(roots, normalized.first, targetId, position);
    }

    var currentRoots = roots;
    final allSteps = <OutlineMoveStep>[];
    String? expandParentId;

    switch (position) {
      case BookmarkDropPosition.before:
      case BookmarkDropPosition.rootBefore:
        for (final id in normalized) {
          final step = move(currentRoots, id, targetId, position);
          currentRoots = step.roots;
          allSteps.addAll(step.steps);
        }
      case BookmarkDropPosition.after:
        var anchorId = targetId;
        for (final id in normalized) {
          final step = move(
            currentRoots,
            id,
            anchorId,
            BookmarkDropPosition.after,
          );
          currentRoots = step.roots;
          allSteps.addAll(step.steps);
          anchorId = id;
        }
      case BookmarkDropPosition.rootAfter:
        var anchorId = targetId;
        for (var i = 0; i < normalized.length; i++) {
          final id = normalized[i];
          final pos = i == 0
              ? BookmarkDropPosition.rootAfter
              : BookmarkDropPosition.after;
          final step = move(currentRoots, id, anchorId, pos);
          currentRoots = step.roots;
          allSteps.addAll(step.steps);
          anchorId = id;
        }
      case BookmarkDropPosition.into:
        expandParentId = targetId;
        for (final id in normalized) {
          final step = move(
            currentRoots,
            id,
            targetId,
            BookmarkDropPosition.into,
          );
          currentRoots = step.roots;
          allSteps.addAll(step.steps);
        }
    }

    _verifyTreeIntegrity(roots, currentRoots);
    return BookmarkMoveResult<T>(
      roots: currentRoots,
      steps: List<OutlineMoveStep>.unmodifiable(allSteps),
      pathsById: indexPaths(currentRoots),
      autoExpandParentId: expandParentId,
      changed: allSteps.isNotEmpty,
    );
  }

  /// Moves [sourceId] one slot earlier among its siblings.
  static BookmarkMoveResult<T> moveUp<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
  ) {
    final paths = indexPaths(roots);
    final path = paths[sourceId];
    if (path == null) throw StateError('Bookmark not found.');
    if (path.last == 0) {
      throw StateError('That bookmark is already first in its section.');
    }
    final parentId = _parentIdAt(roots, path);
    return moveToSiblingIndex(roots, sourceId, parentId, path.last - 1);
  }

  /// Moves [sourceId] one slot later among its siblings.
  static BookmarkMoveResult<T> moveDown<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
  ) {
    final paths = indexPaths(roots);
    final path = paths[sourceId];
    if (path == null) throw StateError('Bookmark not found.');
    final siblings = _childrenAt(roots, path.sublist(0, path.length - 1));
    if (path.last + 1 >= siblings.length) {
      throw StateError('That bookmark is already last in its section.');
    }
    final parentId = _parentIdAt(roots, path);
    return moveToSiblingIndex(roots, sourceId, parentId, path.last + 1);
  }

  /// Indents [sourceId] by nesting it as the last child of its immediately
  /// preceding sibling.
  static BookmarkMoveResult<T> indent<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
  ) {
    final paths = indexPaths(roots);
    final path = paths[sourceId];
    if (path == null) throw StateError('Bookmark not found.');
    if (path.last == 0) {
      throw StateError('Cannot indent the first bookmark in a section.');
    }
    final siblings = _childrenAt(roots, path.sublist(0, path.length - 1));
    final previousSibling = siblings[path.last - 1];
    return moveInto(roots, sourceId, previousSibling.id);
  }

  /// Outdents [sourceId] one level, placing it immediately after its parent.
  static BookmarkMoveResult<T> outdent<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
  ) {
    final paths = indexPaths(roots);
    final path = paths[sourceId];
    if (path == null) throw StateError('Bookmark not found.');
    if (path.length <= 1) {
      throw StateError('Bookmark is already at the top level.');
    }
    final parentId = _parentIdAt(roots, path)!;
    return moveAfter(roots, sourceId, parentId);
  }

  /// Unnests [sourceId] directly to the root level immediately after its
  /// top-level ancestor.
  static BookmarkMoveResult<T> moveToTopLevel<T>(
    List<BookmarkMoveNode<T>> roots,
    String sourceId,
  ) {
    final paths = indexPaths(roots);
    final path = paths[sourceId];
    if (path == null) throw StateError('Bookmark not found.');
    if (path.length <= 1) {
      throw StateError('Bookmark is already at the top level.');
    }
    final topAncestor = roots[path.first];
    return moveAfter(roots, sourceId, topAncestor.id);
  }

  static ({List<int>? targetParentPath, int targetIndex})
  _resolveDestination<T>(
    List<BookmarkMoveNode<T>> roots,
    List<int> sourcePath,
    List<int> targetPath,
    BookmarkDropPosition position,
  ) {
    final sourceParent = sourcePath.sublist(0, sourcePath.length - 1);

    switch (position) {
      case BookmarkDropPosition.before:
        final targetParent = targetPath.sublist(0, targetPath.length - 1);
        final sameParent = _samePath(sourceParent, targetParent);
        var idx = targetPath.last;
        if (sameParent && sourcePath.last < targetPath.last) {
          idx -= 1;
        }
        return (
          targetParentPath: targetParent.isEmpty ? null : targetParent,
          targetIndex: idx,
        );

      case BookmarkDropPosition.after:
        final targetParent = targetPath.sublist(0, targetPath.length - 1);
        final sameParent = _samePath(sourceParent, targetParent);
        var idx = targetPath.last + 1;
        if (sameParent && sourcePath.last < targetPath.last) {
          idx -= 1;
        }
        return (
          targetParentPath: targetParent.isEmpty ? null : targetParent,
          targetIndex: idx,
        );

      case BookmarkDropPosition.into:
        final targetNode = _nodeAt(roots, targetPath);
        final sameParent = _samePath(sourceParent, targetPath);
        final idx = sameParent
            ? targetNode.children.length - 1
            : targetNode.children.length;
        return (targetParentPath: targetPath, targetIndex: idx);

      case BookmarkDropPosition.rootBefore:
        final rootTargetIdx = targetPath.first;
        final sameRoot = sourceParent.isEmpty;
        var idx = rootTargetIdx;
        if (sameRoot && sourcePath.last < rootTargetIdx) {
          idx -= 1;
        }
        return (targetParentPath: null, targetIndex: idx);

      case BookmarkDropPosition.rootAfter:
        final rootTargetIdx = targetPath.first;
        final sameRoot = sourceParent.isEmpty;
        var idx = rootTargetIdx + 1;
        if (sameRoot && sourcePath.last < rootTargetIdx) {
          idx -= 1;
        }
        return (targetParentPath: null, targetIndex: idx);
    }
  }

  static BookmarkMoveValidation _validateResolved<T>(
    List<BookmarkMoveNode<T>> roots,
    List<int> sourcePath,
    List<int>? targetParentPath,
    int targetIndex,
  ) {
    final normalizedTargetParent = targetParentPath ?? const <int>[];
    if (normalizedTargetParent.isNotEmpty &&
        isSameOrDescendantPath(sourcePath, normalizedTargetParent)) {
      return const BookmarkMoveValidation.invalid(
        'Cannot move a bookmark inside itself or one of its descendants.',
      );
    }
    final sourceParent = sourcePath.sublist(0, sourcePath.length - 1);
    final sameParent = _samePath(sourceParent, normalizedTargetParent);
    final destinationChildren = _childrenAt(roots, normalizedTargetParent);
    final maxPostRemovalIndex = sameParent
        ? destinationChildren.length - 1
        : destinationChildren.length;
    if (targetIndex < 0 || targetIndex > maxPostRemovalIndex) {
      return const BookmarkMoveValidation.invalid(
        'Invalid destination bookmark index.',
      );
    }
    if (sameParent && sourcePath.last == targetIndex) {
      return const BookmarkMoveValidation.valid(isNoOp: true);
    }
    return const BookmarkMoveValidation.valid();
  }

  static BookmarkMoveResult<T> _executeSingleMove<T>(
    List<BookmarkMoveNode<T>> roots, {
    required List<int> sourcePath,
    required List<int>? targetParentPath,
    required int targetIndex,
    String? autoExpandParentId,
  }) {
    final normalizedTargetParent =
        (targetParentPath == null || targetParentPath.isEmpty)
        ? null
        : List<int>.unmodifiable(targetParentPath);

    final step = OutlineMoveStep(
      sourcePath: List<int>.unmodifiable(sourcePath),
      targetParentPath: normalizedTargetParent,
      targetIndex: targetIndex,
    );

    final movingNode = _nodeAt(roots, sourcePath);
    final targetParentId = normalizedTargetParent == null
        ? null
        : _nodeAt(roots, normalizedTargetParent).id;

    // 1. Immutably remove movingNode from its original location.
    final withoutSource = _removeAt(roots, sourcePath);

    // 2. Locate targetParent in the post-removal tree by stable ID (safe even
    //    when removing the source shifted sibling indices of ancestors!).
    final List<BookmarkMoveNode<T>> updatedRoots;
    if (targetParentId == null) {
      final next = List<BookmarkMoveNode<T>>.of(withoutSource);
      next.insert(targetIndex, movingNode);
      updatedRoots = List<BookmarkMoveNode<T>>.unmodifiable(next);
    } else {
      final postRemovalPaths = indexPaths(withoutSource);
      final postParentPath = postRemovalPaths[targetParentId];
      if (postParentPath == null) {
        throw StateError('Destination parent vanished during move.');
      }
      updatedRoots = _insertChildAt(
        withoutSource,
        postParentPath,
        targetIndex,
        movingNode,
      );
    }

    _verifyTreeIntegrity(roots, updatedRoots);
    return BookmarkMoveResult<T>(
      roots: updatedRoots,
      steps: List<OutlineMoveStep>.unmodifiable([step]),
      pathsById: indexPaths(updatedRoots),
      autoExpandParentId: autoExpandParentId,
      changed: true,
    );
  }

  static void _verifyTreeIntegrity<T>(
    List<BookmarkMoveNode<T>> before,
    List<BookmarkMoveNode<T>> after,
  ) {
    final beforeCount = countNodes(before);
    final afterCount = countNodes(after);
    if (beforeCount != afterCount) {
      throw StateError(
        'Bookmark tree integrity failed: node count changed ($beforeCount -> $afterCount).',
      );
    }
    final seen = <String>{};
    void verifyUnique(List<BookmarkMoveNode<T>> nodes) {
      for (final node in nodes) {
        if (!seen.add(node.id)) {
          throw StateError(
            'Bookmark tree integrity failed: duplicate bookmark ID "${node.id}".',
          );
        }
        verifyUnique(node.children);
      }
    }

    verifyUnique(after);
  }

  static List<BookmarkMoveNode<T>> _removeAt<T>(
    List<BookmarkMoveNode<T>> nodes,
    List<int> path,
  ) {
    final index = path.first;
    if (path.length == 1) {
      final next = List<BookmarkMoveNode<T>>.of(nodes)..removeAt(index);
      return List<BookmarkMoveNode<T>>.unmodifiable(next);
    }
    final child = nodes[index];
    final nextChild = child.copyWith(
      children: _removeAt(child.children, path.sublist(1)),
    );
    final next = List<BookmarkMoveNode<T>>.of(nodes);
    next[index] = nextChild;
    return List<BookmarkMoveNode<T>>.unmodifiable(next);
  }

  static List<BookmarkMoveNode<T>> _insertChildAt<T>(
    List<BookmarkMoveNode<T>> nodes,
    List<int> parentPath,
    int insertIndex,
    BookmarkMoveNode<T> item,
  ) {
    final index = parentPath.first;
    final current = nodes[index];
    final BookmarkMoveNode<T> updated;
    if (parentPath.length == 1) {
      final nextChildren = List<BookmarkMoveNode<T>>.of(current.children)
        ..insert(insertIndex, item);
      updated = current.copyWith(children: nextChildren);
    } else {
      updated = current.copyWith(
        children: _insertChildAt(
          current.children,
          parentPath.sublist(1),
          insertIndex,
          item,
        ),
      );
    }
    final next = List<BookmarkMoveNode<T>>.of(nodes);
    next[index] = updated;
    return List<BookmarkMoveNode<T>>.unmodifiable(next);
  }

  static List<BookmarkMoveNode<T>> _childrenAt<T>(
    List<BookmarkMoveNode<T>> roots,
    List<int> parentPath,
  ) {
    var items = roots;
    for (final idx in parentPath) {
      if (idx < 0 || idx >= items.length) {
        throw RangeError('Invalid bookmark path.');
      }
      items = items[idx].children;
    }
    return items;
  }

  static BookmarkMoveNode<T> _nodeAt<T>(
    List<BookmarkMoveNode<T>> roots,
    List<int> path,
  ) {
    if (path.isEmpty) throw ArgumentError('Bookmark path cannot be empty.');
    final siblings = _childrenAt(roots, path.sublist(0, path.length - 1));
    if (path.last < 0 || path.last >= siblings.length) {
      throw RangeError('Invalid bookmark path.');
    }
    return siblings[path.last];
  }

  static String? _parentIdAt<T>(
    List<BookmarkMoveNode<T>> roots,
    List<int> path,
  ) {
    if (path.length <= 1) return null;
    return _nodeAt(roots, path.sublist(0, path.length - 1)).id;
  }

  static bool _samePath(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
