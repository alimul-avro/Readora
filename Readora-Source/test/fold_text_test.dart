import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:readora/bookmarks/outline_diff.dart';
import 'package:readora/core/fold_text.dart';
import 'package:readora/reader/bookmark_check.dart';

List<String> found(String text, SearchPattern pattern) => [
  for (final match in pattern.allMatches(text))
    text.substring(match.start, match.end),
];

void main() {
  test('finds words despite accents, capitals and ligatures', () {
    expect(found('Un CAFÉ, un café', SearchPattern('cafe')), ['CAFÉ', 'café']);
    expect(found('cafe\u0301!', SearchPattern('cafe')), ['cafe\u0301']);
    expect(found('the ﬁrst', SearchPattern('first')), ['ﬁrst']);
    expect(found('Ärger', SearchPattern('arger', plain: false)), isEmpty);
    expect(found('Cat cat', SearchPattern('Cat', matchCase: true)), ['Cat']);
  });

  test('finds words that are split at the end of a line', () {
    expect(found('an exam-\r\nple here', SearchPattern('example')), [
      'exam-\r\nple',
    ]);
    expect(found('well-\nknown', SearchPattern('well-known')), [
      'well-\nknown',
    ]);
    expect(found('two\n  words', SearchPattern('two words')), ['two\n  words']);
  });

  test('whole words also work in Bangla', () {
    expect(found('cat concat cats', SearchPattern('cat', wholeWords: true)), [
      'cat',
    ]);
    expect(found('আমি আমিও', SearchPattern('আমি', wholeWords: true)), ['আমি']);
  });

  test('the ways to write Bangla are the same', () {
    // One sign, and the same as two signs.
    expect(found('বাড\u09BCি', SearchPattern('বাড়ি')).length, 1);
    expect(found('ক\u09C7\u09BEন', SearchPattern('কোন')).length, 1);
    // The sign before its letter, as some PDFs have it.
    expect(found('\u09BFদন', SearchPattern('দিন')), ['\u09BFদন']);
    expect(found('২০২৬', SearchPattern('2026')), ['২০২৬']);
    expect(found('ক্\u200Dষ', SearchPattern('ক্ষ')).length, 1);
  });

  BookmarkNode node(String id, int? page, [List<BookmarkNode>? inside]) =>
      BookmarkNode(
        id: id,
        title: id.split('#').first,
        payload: PdfOutlineNode(
          title: id,
          dest: page == null ? null : destAt(page, null),
          children: const [],
        ),
        children: inside ?? const [],
      );
  int? pageOf(BookmarkNode node) => node.payload.dest?.pageNumber;

  test('finds double and broken bookmarks, and sorts by page', () {
    final tree = [
      node('B', 5),
      node('Part', null, [node('b#2', 5), node('Lost', 99)]),
      node('A', 2),
      node('Empty', null),
    ];
    expect(
      {
        for (final fault in findBookmarkFaults(tree, 10, pageOf))
          fault.id: fault.problem,
      },
      {
        'b#2': BookmarkProblem.double,
        'Lost': BookmarkProblem.outside,
        'Empty': BookmarkProblem.noPage,
      },
    );
    expect(
      [for (final node in sortedByPage(tree, pageOf)) node.id],
      ['A', 'Empty', 'B', 'Part'],
    );
    expect(withoutBookmarks(tree, {'b#2', 'A'}).map((n) => n.children.length), [
      0,
      1,
      0,
    ]);
  });

  test('a new bookmark keeps its exact place', () {
    final added = BookmarkNode(
      id: 'new:1',
      title: 'Here',
      payload: PdfOutlineNode(
        title: 'Here',
        dest: destAt(3, 420),
        children: const [],
      ),
      children: const [],
    );
    final diff = diffOutline(const [], [added], const {});
    expect(topOf(diff.tree.single.payload.dest), 420);
  });
}
