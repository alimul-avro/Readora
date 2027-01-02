import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:pdfrx/pdfrx.dart' show PdfPageText;

import '../bookmarks/bookmark_move_engine.dart';
import '../core/fold_text.dart';
import '../markup/text_marks.dart' show MarkRect;

/// A paragraph of a page, without the line breaks that only fit the page.
typedef Paragraph = ({String text, bool heading});

typedef _Line = ({
  String text,
  double left,
  double right,
  double top,
  double bottom,
});

/// Joins the lines of a page to paragraphs.
List<Paragraph> paragraphsOf(PdfPageText page) {
  final lines = _linesOf(page);
  if (lines.isEmpty) return [];
  // The size that most letters have is the size of the text.
  final sizes = <int, int>{};
  for (final line in lines) {
    final size = ((line.top - line.bottom) * 2).round();
    sizes[size] = (sizes[size] ?? 0) + line.text.length;
  }
  final body =
      sizes.entries.reduce((a, b) => b.value > a.value ? b : a).key / 2;
  final right = lines.map((line) => line.right).reduce(math.max);
  final width = right - lines.map((line) => line.left).reduce(math.min);

  final result = <Paragraph>[];
  final text = StringBuffer();
  var heading = false;
  void finish() {
    if (text.isNotEmpty) result.add((text: text.toString(), heading: heading));
    text.clear();
  }

  bool large(_Line line) =>
      line.top - line.bottom > body * 1.22 && line.text.length < 160;
  _Line? last;
  for (final line in lines) {
    final before = last;
    last = line;
    if (before != null && text.isNotEmpty) {
      final height = before.top - before.bottom;
      final ended = RegExp(r'[.!?:;।。！？…]["”’»)\]]*$').hasMatch(before.text);
      final up = line.top > before.top + height;
      final apart =
          !up && before.bottom - line.top > math.max(height, body) * .95;
      final short = before.right < right - width * .14;
      final indented = line.left > before.left + body * .8;
      final item = RegExp(r'^([•▪◦‣●○–—*-]|\(?\d{1,3}[.)]|\(?[a-zA-Z][.)])\s')
          .hasMatch(line.text);
      if (large(line) != heading ||
          apart ||
          item ||
          ended && (short || indented)) {
        finish();
      } else if (RegExp(
            r'\p{L}[-\u00AD]$',
            unicode: true,
          ).hasMatch(before.text) &&
          RegExp(r'^\p{Ll}', unicode: true).hasMatch(line.text)) {
        final joined = text.toString();
        text
          ..clear()
          ..write(joined.substring(0, joined.length - 1))
          ..write(line.text);
        continue;
      } else {
        text.write(' ');
      }
    }
    if (text.isEmpty) heading = large(line);
    text.write(line.text);
  }
  finish();
  return result;
}

/// Where the text is: one column, or two of them. All places go from 0 to 1, from the top.
List<Rect> columnsOf(PdfPageText page, double width, double height) {
  final lines = [
    for (final line in _linesOf(page))
      if (line.text.length > 2) line,
  ];
  if (lines.isEmpty) return const [];
  Rect around(Iterable<_Line> part) => Rect.fromLTRB(
    (part.map((l) => l.left).reduce(math.min) / width).clamp(0, 1),
    (1 - part.map((l) => l.top).reduce(math.max) / height).clamp(0, 1),
    (part.map((l) => l.right).reduce(math.max) / width).clamp(0, 1),
    (1 - part.map((l) => l.bottom).reduce(math.min) / height).clamp(0, 1),
  );
  final whole = around(lines);
  final middle = (whole.left + whole.right) / 2 * width;
  final slack = width * .015;
  final left = lines.where((l) => l.right <= middle + slack).toList();
  final right = lines.where((l) => l.left >= middle - slack).toList();
  // Titles and wide pictures may cross the middle, but most lines of two columns don't.
  if (left.length < 4 ||
      right.length < 4 ||
      left.length + right.length < lines.length * .7) {
    return [whole];
  }
  final a = around(left), b = around(right);
  if (a.width < whole.width * .25 || b.width < whole.width * .25) {
    return [whole];
  }
  // What goes over both belongs to the first.
  return [Rect.fromLTRB(a.left, whole.top, a.right, a.bottom), b];
}

List<_Line> _linesOf(PdfPageText page) {
  final lines = <_Line>[];
  final text = page.fullText;
  var start = 0;
  while (start < text.length) {
    var end = text.indexOf('\n', start);
    if (end < 0) end = text.length;
    var left = double.infinity, bottom = double.infinity;
    var right = double.negativeInfinity, top = double.negativeInfinity;
    for (var i = start; i < end && i < page.charRects.length; i++) {
      final rect = page.charRects[i];
      if (text[i].trim().isEmpty || rect.isEmpty) continue;
      left = math.min(left, rect.left);
      right = math.max(right, rect.right);
      top = math.max(top, rect.top);
      bottom = math.min(bottom, rect.bottom);
    }
    final line = text
        .substring(start, end)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (line.isNotEmpty && right > left) {
      lines.add((
        text: line,
        left: left,
        right: right,
        top: top,
        bottom: bottom,
      ));
    }
    start = end + 1;
  }
  return lines;
}

/// The text inside [rects], such as that under a highlight.
String textIn(PdfPageText page, List<MarkRect> rects) {
  final text = StringBuffer();
  final all = page.fullText;
  var gap = false;
  for (var i = 0; i < all.length && i < page.charRects.length; i++) {
    final rect = page.charRects[i];
    final x = (rect.left + rect.right) / 2, y = (rect.top + rect.bottom) / 2;
    if (all[i].trim().isEmpty ||
        !rects.any((r) => x >= r.$1 && x <= r.$3 && y >= r.$2 && y <= r.$4)) {
      gap = true;
      continue;
    }
    if (gap && text.isNotEmpty) text.write(' ');
    gap = false;
    text.write(all[i]);
  }
  return text.toString();
}

/// Cuts text into sentences that a voice can read one after the other.
List<String> sentencesOf(List<Paragraph> paragraphs) {
  const most = 300;
  final result = <String>[];
  for (final paragraph in paragraphs) {
    var start = 0;
    final text = paragraph.text;
    for (final match in RegExp(
      r'''[.!?।。！？…]+["”’»)\]']*(\s+|(?<=[。！？]))''',
    ).allMatches(text)) {
      final end = match.end;
      final sentence = text.substring(start, end).trim();
      // "Dr." and "3." don't end a sentence.
      if (RegExp(
            r'(^|\s)(\p{L}{1,3}|\d+)\.$',
            unicode: true,
          ).hasMatch(sentence) &&
          sentence.length < 60) {
        continue;
      }
      result.add(sentence);
      start = end;
    }
    result.add(text.substring(start).trim());
  }
  return [
    for (final sentence in result)
      if (RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(sentence))
        ..._pieces(sentence, most),
  ];
}

Iterable<String> _pieces(String text, int most) sync* {
  var rest = text;
  while (rest.length > most) {
    var cut = rest.lastIndexOf(RegExp(r'[,;:]\s'), most);
    if (cut < most ~/ 3) cut = rest.lastIndexOf(' ', most);
    if (cut < 1) cut = most - 1;
    yield rest.substring(0, cut + 1).trim();
    rest = rest.substring(cut + 1).trim();
  }
  if (rest.isNotEmpty) yield rest;
}

/// The first page after the chapter that [page] is in, or null when the bookmarks don't tell.
int? chapterEnd<T>(
  List<BookmarkMoveNode<T>> tree,
  int page,
  int pageCount,
  int? Function(BookmarkMoveNode<T> node) pageOf,
) {
  var nodes = tree;
  // Often everything is below one bookmark with the title of the book.
  while (nodes.length == 1 && nodes.single.children.length > 1) {
    nodes = nodes.single.children;
  }
  final starts = nodes.map(pageOf).nonNulls.toSet().toList()..sort();
  if (starts.length < 2) return null;
  for (final start in starts) {
    if (start > page) return start;
  }
  return pageCount + 1;
}

/// Learns how long the reader needs for a page.
class ReadingPace {
  ReadingPace([this.seconds]);

  /// For one page. Null until it is known.
  double? seconds;
  int _measured = 0;

  /// A page was left after [time]. Turning pages quickly isn't reading, and neither is a break.
  void left(Duration time) {
    if (time < const Duration(seconds: 5) ||
        time > const Duration(minutes: 8)) {
      return;
    }
    final now = time.inMilliseconds / 1000;
    final before = seconds;
    // The first pages count more, so that it is soon about right.
    final weight = before == null ? 1.0 : math.max(.15, 1 / (++_measured + 1));
    seconds = before == null ? now : before + (now - before) * weight;
  }

  /// Such as "12 min left in this chapter".
  String? timeLeft(int pages) {
    final pace = seconds;
    if (pace == null || pages < 1) return null;
    final minutes = (pace * pages / 60).round();
    if (minutes < 1) return 'Less than a minute left in this chapter';
    if (minutes < 60) return '$minutes min left in this chapter';
    return '${minutes ~/ 60} h ${minutes % 60} min left in this chapter';
  }
}

/// A place where a text was found, with the words around it.
typedef TextHit = ({int start, String before, String match, String after});

/// Finds [query] in [text]. Case, accents and line breaks don't matter.
List<TextHit> findText(String text, String query, {int most = 20}) => [
  for (final match in SearchPattern(query).allMatches(text).take(most))
    textAround(text, match.start, match.end),
];

/// What is between [start] and [end], with the words around it.
TextHit textAround(String text, int start, int end) {
  String clean(String part) => part.replaceAll(RegExp(r'\s+'), ' ');
  return (
    start: start,
    before: clean(text.substring(math.max(0, start - 40), start)),
    match: clean(text.substring(start, end)),
    after: clean(text.substring(end, math.min(text.length, end + 60))),
  );
}
