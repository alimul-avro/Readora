import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:pdfrx/pdfrx.dart';

import '../bookmarks/outline_diff.dart';
import '../markup/text_marks.dart';
import 'document_session.dart';

/// The work on one PDF: changes that aren't saved yet, and the steps for undo and redo. It is kept
/// in the database, so that a crash loses nothing and undo also works after closing the PDF.
class WorkJournal {
  const WorkJournal({
    required this.saved,
    required this.tree,
    required this.pages,
    this.undo = const [],
    this.redo = const [],
    this.added = const [],
    this.removed = const [],
    this.saves = 0,
  });

  /// The bookmarks in the PDF. The rest only counts while the PDF still has them.
  final List<BookmarkNode> saved;
  final List<BookmarkNode> tree;
  final Map<String, int> pages;
  final List<BookmarkHistoryEntry> undo;
  final List<BookmarkHistoryEntry> redo;

  /// Marks that the PDF doesn't have yet, and those that have to go.
  final List<TextMark> added;
  final List<TextMark> removed;

  /// How often the PDF was saved since it was last written from the start.
  final int saves;

  static String settingKey(String id) => 'work:$id';

  /// More bookmarks than this, all steps together, would make saving the work slow.
  static const _most = 20000;

  bool get hasPendingBookmarks => pages.isNotEmpty || !_same(saved, tree);

  bool get hasPendingChanges =>
      added.isNotEmpty || removed.isNotEmpty || hasPendingBookmarks;

  bool get isEmpty =>
      !hasPendingChanges && undo.isEmpty && redo.isEmpty && saves == 0;

  static bool _same(List<BookmarkNode> a, List<BookmarkNode> b) =>
      identical(a, b) ||
      a.length == b.length &&
          [for (var i = 0; i < a.length; i++) i].every(
            (i) =>
                a[i].id == b[i].id &&
                a[i].title == b[i].title &&
                a[i].color == b[i].color &&
                _same(a[i].children, b[i].children),
          );

  Future<String> encode() async {
    var left = _most;
    List<BookmarkHistoryEntry> fitting(List<BookmarkHistoryEntry> steps) {
      final kept = <BookmarkHistoryEntry>[];
      for (final step in steps.reversed.take(10)) {
        left -= _count(step.tree);
        if (left < 0) break;
        kept.add(step);
      }
      return kept.reversed.toList();
    }

    Object step(BookmarkHistoryEntry entry) => [
      _tree(entry.tree),
      entry.bookmarkOverrides,
    ];
    final data = {
      'saved': _tree(saved),
      'tree': _tree(tree),
      'pages': pages,
      'undo': fitting(undo).map(step).toList(),
      'redo': fitting(redo).map(step).toList(),
      'added': added.map(_mark).toList(),
      'removed': removed.map(_mark).toList(),
      'saves': saves,
    };
    return _count(tree) > 500
        ? Isolate.run(() => jsonEncode(data))
        : jsonEncode(data);
  }

  static WorkJournal? decode(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      final data = jsonDecode(text) as Map<String, Object?>;
      Map<String, int> pages(Object? from) =>
          (from! as Map).cast<String, int>();
      List<BookmarkHistoryEntry> steps(Object? from) => [
        for (final item in from! as List)
          BookmarkHistoryEntry(
            tree: _readTree((item as List)[0]),
            bookmarkOverrides: Map.of(pages(item[1])),
          ),
      ];
      List<TextMark> marks(Object? from) => [
        for (final item in from! as List) _readMark(item as List),
      ];
      return WorkJournal(
        saved: _readTree(data['saved']),
        tree: _readTree(data['tree']),
        pages: Map.of(pages(data['pages'])),
        undo: steps(data['undo']),
        redo: steps(data['redo']),
        added: marks(data['added']),
        removed: marks(data['removed']),
        saves: data['saves'] as int? ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  static int _count(List<BookmarkNode> nodes) => nodes.fold(
    nodes.length,
    (sum, node) => math.min(1 << 30, sum + node.descendantCount),
  );

  static List<Object?> _tree(List<BookmarkNode> nodes) => [
    for (final node in nodes)
      [
        node.id,
        node.title,
        node.payload.dest?.pageNumber,
        node.payload.dest?.command.name,
        node.payload.dest?.params,
        node.color,
        if (node.children.isNotEmpty) _tree(node.children),
      ],
  ];

  static List<BookmarkNode> _readTree(Object? from) => [
    for (final item in (from! as List).cast<List<Object?>>())
      BookmarkNode(
        id: item[0]! as String,
        title: item[1]! as String,
        color: item[5] as int?,
        payload: PdfOutlineNode(
          title: item[1]! as String,
          dest: item[2] == null
              ? null
              : PdfDest(
                  item[2]! as int,
                  PdfDestCommand.values.byName(item[3]! as String),
                  [
                    for (final value in item[4] as List? ?? const [])
                      (value as num?)?.toDouble(),
                  ],
                ),
          children: const [],
        ),
        children: item.length > 6 ? _readTree(item[6]) : const [],
      ),
  ];

  static List<Object?> _mark(TextMark mark) => [
    mark.page,
    mark.kind.name,
    [
      for (final (left, bottom, right, top) in mark.rects)
        [left, bottom, right, top],
    ],
    mark.text,
    mark.color,
    mark.name,
    mark.object,
  ];

  static TextMark _readMark(List<Object?> item) => TextMark(
    page: item[0]! as int,
    kind: MarkKind.values.byName(item[1]! as String),
    rects: [
      for (final rect in (item[2]! as List).cast<List<Object?>>())
        (
          (rect[0]! as num).toDouble(),
          (rect[1]! as num).toDouble(),
          (rect[2]! as num).toDouble(),
          (rect[3]! as num).toDouble(),
        ),
    ],
    text: item[3]! as String,
    color: item[4]! as int,
    name: item[5] as String?,
    object: item[6] as int?,
  );
}
