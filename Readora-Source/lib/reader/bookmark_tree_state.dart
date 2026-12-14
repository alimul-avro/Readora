import 'dart:convert';

/// Lightweight descriptor of an outline node used to compute stable
/// content-based identifiers without depending on array indices.
class OutlineNodeIdentity {
  const OutlineNodeIdentity({
    required this.title,
    required this.pageNumber,
    required this.children,
  });

  final String title;
  final int? pageNumber;
  final List<OutlineNodeIdentity> children;
}

/// Manages persistent expanded/collapsed state for a document's bookmark tree
/// using **stable content-based identifiers** rather than positional indices.
///
/// Storing explicit [expanded] and [collapsed] ID sets means:
/// * User-collapsed folders remain collapsed after reopening or restarting.
/// * Inserting, deleting, or reordering siblings never assigns an old
///   expansion state to a different bookmark.
/// * Newly added folders not yet seen by the user adopt sensible defaults.
class BookmarkTreeState {
  BookmarkTreeState({Set<String>? expanded, Set<String>? collapsed})
    : expanded = Set<String>.from(expanded ?? const <String>{}),
      collapsed = Set<String>.from(collapsed ?? const <String>{});

  final Set<String> expanded;
  final Set<String> collapsed;

  /// Computes a canonical, index-independent identifier for every node in
  /// [roots], keyed by its positional path string (`"0"`, `"0.1"`, etc.).
  ///
  /// Duplicate sibling titles pointing to the same page are disambiguated by
  /// their occurrence count among identical siblings (`#0`, `#1`, …).
  static Map<String, String> buildStableIds(List<OutlineNodeIdentity> roots) {
    final result = <String, String>{};

    void walk(
      List<OutlineNodeIdentity> nodes,
      String parentStableId,
      List<int> path,
    ) {
      final siblingCounts = <String, int>{};
      for (var i = 0; i < nodes.length; i++) {
        final node = nodes[i];
        final normalizedTitle = node.title
            .trim()
            .replaceAll(RegExp(r'\s+'), ' ')
            .replaceAll('/', '%2F')
            .replaceAll('|', '%7C');
        // Deliberately omit destination page so reassigning a bookmark's
        // destination page preserves its stable identity and tree state.
        final baseKey = normalizedTitle;
        final occ = siblingCounts[baseKey] ?? 0;
        siblingCounts[baseKey] = occ + 1;

        final segment = occ == 0 ? baseKey : '$baseKey#$occ';
        final stableId = parentStableId.isEmpty
            ? segment
            : '$parentStableId/$segment';
        final nextPath = [...path, i];
        result[nextPath.join('.')] = stableId;
        if (node.children.isNotEmpty) {
          walk(node.children, stableId, nextPath);
        }
      }
    }

    walk(roots, '', const []);
    return result;
  }

  /// Resolves whether the folder with [stableId] should be expanded.
  bool isExpanded(String stableId, {required bool defaultExpanded}) {
    if (collapsed.contains(stableId)) return false;
    if (expanded.contains(stableId)) return true;
    return defaultExpanded;
  }

  /// Records an explicit user expand/collapse toggle for [stableId].
  void setExpanded(String stableId, bool open) {
    if (open) {
      collapsed.remove(stableId);
      expanded.add(stableId);
    } else {
      expanded.remove(stableId);
      collapsed.add(stableId);
    }
  }

  /// Removes stale IDs that no longer exist in [validStableIds] so renamed or
  /// deleted bookmarks do not accumulate unbounded storage.
  void prune(Set<String> validStableIds) {
    expanded.removeWhere((id) => !validStableIds.contains(id));
    collapsed.removeWhere((id) => !validStableIds.contains(id));
  }

  String encode() => jsonEncode({
    'v': 2,
    'expanded': expanded.toList()..sort(),
    'collapsed': collapsed.toList()..sort(),
  });

  factory BookmarkTreeState.decode(String? raw) {
    if (raw == null || raw.isEmpty) return BookmarkTreeState();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final exp = (decoded['expanded'] as List?)?.whereType<String>().toSet();
        final col = (decoded['collapsed'] as List?)
            ?.whereType<String>()
            .toSet();
        return BookmarkTreeState(expanded: exp, collapsed: col);
      }
    } catch (_) {
      // Legacy index-list format or corrupt JSON starts fresh safely.
    }
    return BookmarkTreeState();
  }
}
