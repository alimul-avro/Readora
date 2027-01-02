import 'package:pdfrx/pdfrx.dart';

import 'bookmark_move_engine.dart';

typedef BookmarkNode = BookmarkMoveNode<PdfOutlineNode>;

/// Bookmarks on screen, and what has to change in the PDF to get them.
class OutlineDiff {
  const OutlineDiff(this.tree, this.steps, this.pages);

  final List<BookmarkNode> tree;
  final List<OutlineStep> steps;

  /// Bookmarks of the PDF that open another page than there, by id. One-based.
  final Map<String, int> pages;
}

/// Places on the pages that were set for bookmarks, by id. They count only together with that page.
typedef BookmarkTops = Map<String, ({int page, double top})>;

double? topFor(BookmarkTops tops, String id, int page) => switch (tops[id]) {
  (page: final at, :final top) when at == page => top,
  _ => null,
};

/// [tree] with the pages that [pages] sets, as it is once they are saved.
List<BookmarkNode> withPages(
  List<BookmarkNode> tree,
  Map<String, int> pages, [
  BookmarkTops tops = const {},
]) => [
  for (final node in tree)
    node.copyWith(
      payload: switch (pages[node.id]) {
        final page? => _payload(
          node,
          destAt(page, topFor(tops, node.id, page)),
        ),
        null => node.payload,
      },
      children: withPages(node.children, pages, tops),
    ),
];

/// A place in the PDF, or the whole page.
PdfDest destAt(int page, double? top) => top == null
    ? PdfDest(page, PdfDestCommand.fit, null)
    : PdfDest(page, PdfDestCommand.xyz, [null, top, null]);

double? topOf(PdfDest? dest) => switch (dest) {
  PdfDest(command: PdfDestCommand.xyz, params: [_, final double top, ...]) =>
    top,
  _ => null,
};

/// The [colors] of the bookmarks in the PDF by id, for those of [tree] that have none yet. They
/// come from another reader than the bookmarks, so both must agree.
Map<String, int> colorsById(List<BookmarkNode> tree, List<Object?> colors) {
  final result = <String, int>{};
  bool read(List<BookmarkNode> nodes, List<Object?> colors) {
    if (nodes.length != colors.length) return false;
    for (final (index, node) in nodes.indexed) {
      final [color as int?, children as List<Object?>] =
          colors[index]! as List<Object?>;
      if (color != null && node.color == null) result[node.id] = color;
      if (!read(node.children, children)) return false;
    }
    return true;
  }

  return read(tree, colors) ? result : {};
}

List<BookmarkNode> withColors(
  List<BookmarkNode> tree,
  Map<String, int> colors,
) => [
  for (final node in tree)
    node
        .withColor(node.color ?? colors[node.id])
        .copyWith(children: withColors(node.children, colors)),
];

/// Whether [nodes], as the viewer reads them, are the bookmarks of [tree].
bool sameBookmarks(List<BookmarkNode> tree, List<PdfOutlineNode> nodes) {
  if (tree.length != nodes.length) return false;
  for (final (index, node) in tree.indexed) {
    final other = nodes[index];
    if (node.title != other.title ||
        node.payload.dest?.pageNumber != other.dest?.pageNumber ||
        !sameBookmarks(node.children, other.children)) {
      return false;
    }
  }
  return true;
}

PdfOutlineNode _payload(BookmarkNode node, PdfDest? dest) => PdfOutlineNode(
  title: node.title,
  dest: dest,
  children: node.payload.children,
);

/// Finds the steps from the bookmarks in the PDF, [saved], to [wanted] with the pages [pages].
///
/// Nodes are the same when their ids are. So undo still works after a save, and changes that
/// were made during a save are not lost.
OutlineDiff diffOutline(
  List<BookmarkNode> saved,
  List<BookmarkNode> wanted,
  Map<String, int> pages, [
  BookmarkTops tops = const {},
]) {
  final before = <String, BookmarkNode>{};
  final items = <String, _Item>{};
  final root = _Item('', '', null, null);
  void read(List<BookmarkNode> nodes, _Item parent) {
    for (final node in nodes) {
      final item = _Item(node.id, node.title, node.color, parent);
      before[node.id] = node;
      items[node.id] = item;
      parent.children.add(item);
      read(node.children, item);
    }
  }

  read(saved, root);
  final keep = <String>{};
  void collect(List<BookmarkNode> nodes) {
    for (final node in nodes) {
      keep.add(node.id);
      collect(node.children);
    }
  }

  collect(wanted);
  final steps = <OutlineStep>[];

  // Deleting first keeps the number of moves small. What holds a bookmark that stays goes last.
  bool holdsKept(_Item item) =>
      keep.contains(item.id) || item.children.any(holdsKept);
  void deleteGone(_Item parent) {
    for (final item in parent.children.reversed.toList()) {
      if (holdsKept(item)) {
        deleteGone(item);
      } else {
        steps.add(OutlineDeleteStep(item.path));
        parent.children.remove(item);
      }
    }
  }

  deleteGone(root);

  void move(_Item item, _Item parent, int index) {
    steps.add(
      OutlineMoveStep(
        sourcePath: item.path,
        targetParentPath: parent.path,
        targetIndex: index,
      ),
    );
    item.parent!.children.remove(item);
    parent.children.insert(index, item);
    item.parent = parent;
  }

  int? pageOf(BookmarkNode node) =>
      pages[node.id] ?? node.payload.dest?.pageNumber;
  int? anyPageOf(BookmarkNode node) {
    final page = pageOf(node);
    if (page != null) return page;
    for (final child in node.children) {
      final page = anyPageOf(child);
      if (page != null) return page;
    }
    return null;
  }

  final changedPages = <String, int>{};
  List<BookmarkNode> place(List<BookmarkNode> nodes, _Item parent) {
    final result = <BookmarkNode>[];
    for (final (index, node) in nodes.indexed) {
      final siblings = parent.children;
      var item = items[node.id];
      var dest = node.payload.dest;
      if (item == null) {
        final page = anyPageOf(node) ?? 1;
        final set = pages[node.id];
        final top = set == null
            ? topOf(node.payload.dest)
            : topFor(tops, node.id, set);
        steps.add(OutlineAddStep(parent.path, node.title, page - 1, top));
        item = items[node.id] = _Item(node.id, node.title, null, parent);
        siblings.add(item);
        if (siblings.length - 1 != index) move(item, parent, index);
        dest = destAt(page, top);
      } else {
        if (index >= siblings.length || siblings[index] != item) {
          if (index + 1 < siblings.length && siblings[index + 1] == item) {
            // One bookmark went down. Moving it is less than moving all others up.
            move(siblings[index], parent, siblings.length - 1);
          } else {
            move(item, parent, index);
          }
        }
        if (item.title != node.title) {
          steps.add(OutlineRenameStep(item.path, node.title));
          item.title = node.title;
        }
        final old = before[node.id]?.payload.dest;
        final page = pageOf(node);
        final top = page == null || pages[node.id] == null
            ? null
            : topFor(tops, node.id, page);
        final sameSpot =
            top == null || ((topOf(old) ?? double.infinity) - top).abs() < .01;
        if (page == null || page == old?.pageNumber && sameSpot) {
          dest = old;
        } else {
          changedPages[node.id] = page;
        }
      }
      if (item.color != node.color) {
        steps.add(OutlineColorStep(item.path, node.color));
        item.color = node.color;
      }
      result.add(
        node.copyWith(
          payload: _payload(node, dest),
          children: place(node.children, item),
        ),
      );
    }
    return result;
  }

  final tree = place(wanted, root);

  void deleteRest(List<BookmarkNode> nodes, _Item parent) {
    while (parent.children.length > nodes.length) {
      steps.add(OutlineDeleteStep(parent.children.last.path));
      parent.children.removeLast();
    }
    for (final (index, node) in nodes.indexed) {
      deleteRest(node.children, parent.children[index]);
    }
  }

  deleteRest(wanted, root);
  return OutlineDiff(tree, steps, changedPages);
}

class _Item {
  _Item(this.id, this.title, this.color, this.parent);

  final String id;
  String title;
  int? color;
  _Item? parent;
  final List<_Item> children = [];

  List<int> get path => switch (parent) {
    null => const [],
    final parent => [...parent.path, parent.children.indexOf(this)],
  };
}
