import 'package:flutter_test/flutter_test.dart';
import 'package:readora/reader/bookmark_tree_state.dart';

void main() {
  test('persists collapsed and expanded folders across restarts', () {
    final outline = [
      const OutlineNodeIdentity(
        title: 'Part 1',
        pageNumber: 1,
        children: [
          OutlineNodeIdentity(title: 'Chapter 1', pageNumber: 2, children: []),
        ],
      ),
      const OutlineNodeIdentity(
        title: 'Part 2',
        pageNumber: 10,
        children: [
          OutlineNodeIdentity(title: 'Chapter 2', pageNumber: 11, children: []),
        ],
      ),
    ];

    final ids = BookmarkTreeState.buildStableIds(outline);
    final state = BookmarkTreeState();
    state.setExpanded(ids['0']!, false); // User collapses Part 1
    state.setExpanded(ids['1']!, true); // User keeps Part 2 expanded

    // Simulate app restart via JSON serialization
    final restored = BookmarkTreeState.decode(state.encode());
    expect(restored.isExpanded(ids['0']!, defaultExpanded: true), isFalse);
    expect(restored.isExpanded(ids['1']!, defaultExpanded: false), isTrue);
  });

  test('does not misassign expansion state when outline items shift', () {
    final before = [
      const OutlineNodeIdentity(
        title: 'Intro',
        pageNumber: 1,
        children: [
          OutlineNodeIdentity(title: 'Overview', pageNumber: 1, children: []),
        ],
      ),
      const OutlineNodeIdentity(
        title: 'Methods',
        pageNumber: 5,
        children: [
          OutlineNodeIdentity(title: 'Setup', pageNumber: 6, children: []),
        ],
      ),
    ];

    final beforeIds = BookmarkTreeState.buildStableIds(before);
    final state = BookmarkTreeState();
    // Collapse "Intro" (index 0) and keep "Methods" (index 1) expanded.
    state.setExpanded(beforeIds['0']!, false);
    state.setExpanded(beforeIds['1']!, true);

    // Now insert a brand new bookmark at index 0 AND reorder "Methods" before "Intro".
    final after = [
      const OutlineNodeIdentity(
        title: 'Preface',
        pageNumber: 1,
        children: [
          OutlineNodeIdentity(title: 'Note', pageNumber: 1, children: []),
        ],
      ),
      const OutlineNodeIdentity(
        title: 'Methods',
        pageNumber: 5,
        children: [
          OutlineNodeIdentity(title: 'Setup', pageNumber: 6, children: []),
        ],
      ),
      const OutlineNodeIdentity(
        title: 'Intro',
        pageNumber: 1,
        children: [
          OutlineNodeIdentity(title: 'Overview', pageNumber: 1, children: []),
        ],
      ),
    ];

    final afterIds = BookmarkTreeState.buildStableIds(after);
    // "Preface" (new at index 0) should NOT inherit "Intro"'s collapsed state!
    expect(
      state.isExpanded(afterIds['0']!, defaultExpanded: true),
      isTrue,
      reason: 'New bookmark at index 0 must not inherit old index 0 state',
    );
    // "Methods" (now index 1) stays expanded.
    expect(state.isExpanded(afterIds['1']!, defaultExpanded: false), isTrue);
    // "Intro" (now index 2) stays collapsed!
    expect(state.isExpanded(afterIds['2']!, defaultExpanded: true), isFalse);
  });

  test('disambiguates duplicate sibling titles and prunes deleted IDs', () {
    final outline = [
      const OutlineNodeIdentity(title: 'Notes', pageNumber: 1, children: []),
      const OutlineNodeIdentity(title: 'Notes', pageNumber: 1, children: []),
    ];
    final ids = BookmarkTreeState.buildStableIds(outline);
    expect(ids['0'], isNot(equals(ids['1'])));

    final state = BookmarkTreeState(
      expanded: {ids['0']!, 'stale-deleted-id'},
      collapsed: {ids['1']!, 'another-stale-id'},
    );
    state.prune(ids.values.toSet());
    expect(state.expanded, {ids['0']});
    expect(state.collapsed, {ids['1']});
  });
}
