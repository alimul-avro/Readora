import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart' as doc;
import 'package:pdfrx/pdfrx.dart';
import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/bookmarks/outline_change.dart';
import 'package:readora/bookmarks/outline_diff.dart';

BookmarkNode node(
  String id, {
  String? title,
  int page = 1,
  List<BookmarkNode> children = const [],
}) => BookmarkNode(
  id: id,
  title: title ?? id,
  payload: PdfOutlineNode(
    title: title ?? id,
    dest: PdfDest(page, PdfDestCommand.fit, null),
    children: const [],
  ),
  children: children,
);

String show(
  List<BookmarkNode> nodes, [
  Map<String, int> pages = const {},
]) => nodes
    .map(
      (n) =>
          '${n.title}@${pages[n.id] ?? n.payload.dest?.pageNumber}[${show(n.children, pages)}]',
    )
    .join(',');

String showPdf(List<doc.PdfOutlineItem> items) => items
    .map(
      (i) =>
          '${i.title}@${(i.destination?.pageIndex ?? -2) + 1}[${showPdf(i.children)}]',
    )
    .join(',');

void main() {
  final blank = applyOutlineSteps(
    File('test/fixtures/sample.pdf').readAsBytesSync(),
    const [
      OutlineDeleteStep([0]),
    ],
  );

  test('nothing to do when nothing changed', () {
    final tree = [
      node('a', children: [node('b')]),
      node('c'),
    ];
    final diff = diffOutline(tree, tree, const {});
    expect(diff.steps, isEmpty);
    expect(diff.pages, isEmpty);
    expect(show(diff.tree), show(tree));
  });

  test('moving one bookmark of many takes few steps', () {
    final tree = [for (var i = 0; i < 200; i++) node('$i')];
    for (final moved in [
      [...tree.skip(1), tree.first],
      [tree.last, ...tree.take(199)],
      [
        ...tree.take(50),
        ...tree.skip(51).take(99),
        tree[50],
        ...tree.skip(150),
      ],
    ]) {
      final diff = diffOutline(tree, moved, const {});
      expect(show(diff.tree), show(moved));
      expect(diff.steps.length, lessThanOrEqualTo(2));
    }
    expect(
      diffOutline(tree, tree.skip(3).toList(), const {}).steps,
      hasLength(3),
    );
  });

  test('undo after a save goes back to the old page', () {
    final before = [node('a', page: 1)];
    final saved = withPages(before, {'a': 2});
    final diff = diffOutline(saved, before, const {});
    expect(diff.pages, {'a': 1});
    // And when the wanted page is the saved one, nothing is left to do.
    final same = diffOutline(saved, before, const {'a': 2});
    expect(same.pages, isEmpty);
    expect(show(same.tree), 'a@2[]');
  });

  test('any change of the bookmarks arrives in the PDF', () {
    final random = Random(7);
    var next = 0;
    List<BookmarkNode> make(int depth) => [
      for (var i = random.nextInt(4); i > 0; i--)
        node(
          '${next++}',
          page: 1 + random.nextInt(2),
          children: depth == 0 ? const [] : make(depth - 1),
        ),
    ];
    List<BookmarkNode> shuffle(List<BookmarkNode> tree) {
      final all = <BookmarkNode>[];
      void flatten(List<BookmarkNode> nodes) {
        for (final n in nodes) {
          all.add(n);
          flatten(n.children);
        }
      }

      flatten(tree);
      all.removeWhere((_) => random.nextInt(4) == 0);
      all.shuffle(random);
      final parents = <String, List<String>>{};
      final byId = {for (final n in all) n.id: n};
      for (final (index, n) in all.indexed) {
        final parent = index == 0 || random.nextBool()
            ? ''
            : all[random.nextInt(index)].id;
        (parents[parent] ??= []).add(n.id);
      }
      List<BookmarkNode> build(String parent) => [
        for (final id in parents[parent] ?? const <String>[])
          node(
            id,
            title: random.nextInt(4) == 0 ? '${byId[id]!.title}x' : null,
            page: byId[id]!.payload.dest!.pageNumber,
            children: build(id),
          ),
        if (random.nextInt(3) == 0) node('${next++}', page: 2),
      ];
      return build('');
    }

    for (var round = 0; round < 150; round++) {
      final saved = make(2);
      final wanted = shuffle(saved);
      final pages = <String, int>{
        for (final n in wanted)
          if (random.nextInt(3) == 0) n.id: 1 + random.nextInt(2),
      };
      final first = diffOutline(const [], saved, const {});
      final pdf = applyOutlineSteps(blank, first.steps);
      final diff = diffOutline(saved, wanted, pages);
      final paths = BookmarkMoveEngine.indexPaths(diff.tree);
      final result = applyOutlineSteps(pdf, diff.steps, [
        for (final MapEntry(:key, :value) in diff.pages.entries)
          (path: paths[key]!, pageIndex: value - 1, top: null),
      ]);
      final expected = show(wanted, pages);
      expect(show(diff.tree, diff.pages), expected, reason: 'round $round');
      expect(
        showPdf(doc.PdfOutline.of(doc.PdfDocument.open(result)).items),
        expected,
        reason: 'round $round',
      );
    }
  });

  test('an exact place on the same page is a change, and saved it is none', () {
    BookmarkNode node(double? top) => BookmarkNode(
      id: 'a',
      title: 'A',
      payload: PdfOutlineNode(
        title: 'A',
        dest: destAt(2, top),
        children: const [],
      ),
      children: const [],
    );
    const tops = {'a': (page: 2, top: 300.0)};
    final diff = diffOutline([node(null)], [node(null)], {'a': 2}, tops);
    expect(diff.pages, {'a': 2});
    final saved = withPages(diff.tree, diff.pages, tops);
    expect(topOf(saved.single.payload.dest), 300);
    expect(diffOutline(saved, saved, {'a': 2}, tops).pages, isEmpty);
    expect(topFor(tops, 'a', 3), isNull);
  });
}
