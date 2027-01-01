import 'dart:math' as math;

import 'package:pdfrx/pdfrx.dart' show PdfPageText;

import 'bookmark_text.dart';

/// A row of a page from left to right, and where it starts.
typedef PageRow = ({String text, double left});

/// A line of a printed contents page: a title and the page number that is printed there.
typedef ContentsLine = ({String title, int number, double left});

/// Joins everything that stands at the same height, since a page number at the right edge often
/// counts as a line of its own.
List<PageRow> rowsOfPage(PdfPageText page) {
  final letters =
      <({String text, double x, double right, double y, double h})>[];
  final text = page.fullText;
  for (var i = 0; i < text.length && i < page.charRects.length; i++) {
    final rect = page.charRects[i];
    if (text[i].trim().isEmpty || rect.isEmpty) continue;
    letters.add((
      text: text[i],
      x: rect.left,
      right: rect.right,
      y: (rect.top + rect.bottom) / 2,
      h: rect.height,
    ));
  }
  if (letters.isEmpty) return [];
  // The usual height tells how far apart lines are, and a dot is much lower than a letter.
  final heights = letters.map((letter) => letter.h).toList()..sort();
  final usual = heights[heights.length * 3 ~/ 4];
  letters.sort((a, b) => b.y.compareTo(a.y));
  final rows = <PageRow>[];
  var start = 0;
  while (start < letters.length) {
    var end = start + 1;
    var y = letters[start].y;
    while (end < letters.length && (y - letters[end].y).abs() < usual * .6) {
      // A slow drift stays on the line.
      y += (letters[end].y - y) * .2;
      end++;
    }
    final row = letters.sublist(start, end)..sort((a, b) => a.x.compareTo(b.x));
    final line = StringBuffer(row.first.text);
    for (var i = 1; i < row.length; i++) {
      if (row[i].x - row[i - 1].right > usual * .22) line.write(' ');
      line.write(row[i].text);
    }
    rows.add((text: line.toString(), left: row.first.x));
    start = end;
  }
  return rows;
}

final _contentsLine = RegExp(
  r'^(.*?\p{L}.*?)[\s.·•…_\-–]*[\s.·•…_]\s*(\d{1,4})$',
  unicode: true,
);

/// The lines of a contents page, or none when [rows] aren't one.
List<ContentsLine> contentsOf(List<PageRow> rows) {
  final found = <ContentsLine>[];
  String? before;
  for (final row in rows) {
    final match = _contentsLine.firstMatch(row.text.trim());
    if (match == null) {
      // A long title takes two lines, and only the last has the number.
      before = row.text.trim();
      continue;
    }
    var title = match[1]!.replaceAll(RegExp(r'[\s.·•…_]+$'), '').trim();
    final number = int.parse(match[2]!);
    if (before != null &&
        RegExp(r'^\p{Ll}', unicode: true).hasMatch(title) &&
        before.length > 20) {
      title = '$before $title';
    }
    before = null;
    if (title.length < 2 || title.length > 160 || number == 0) continue;
    found.add((title: title, number: number, left: row.left));
  }
  if (found.length < 4 || found.length < rows.length * .4) return [];
  // The numbers of a contents page go up. Those of a table don't.
  var ordered = 0;
  for (var i = 1; i < found.length; i++) {
    if (found[i].number >= found[i - 1].number) ordered++;
  }
  return ordered >= (found.length - 1) * .85 ? found : [];
}

String _plain(String text) => text.toLowerCase().replaceAll(
  RegExp(r'[^\p{L}\p{N}\p{M}]', unicode: true),
  '',
);

/// How much later the pages are than their printed numbers say: most titles are found again on
/// the page that they belong to. Null when none is. [rowsOf] gives the rows of a one-based page.
Future<int?> findPageOffset(
  List<ContentsLine> contents,
  int firstPage,
  int pageCount,
  Future<List<PageRow>> Function(int page) rowsOf,
) async {
  final votes = <int, int>{};
  final texts = <int, List<String>>{};
  var tried = 0;
  for (final line in contents) {
    final title = _plain(line.title);
    if (title.length < 4) continue;
    if (++tried > 8) break;
    final last = math.min(pageCount, math.max(firstPage, line.number) + 40);
    for (
      var page = math.max(firstPage, line.number - 5);
      page <= last;
      page++
    ) {
      final rows = texts[page] ??= [
        for (final row in await rowsOf(page)) _plain(row.text),
      ];
      var found = false;
      for (var i = 0; i < rows.length && !found; i++) {
        // A title may take two rows, or come after "Chapter 3".
        final text = i + 1 < rows.length ? rows[i] + rows[i + 1] : rows[i];
        found =
            rows[i] == title ||
            text.startsWith(title) ||
            rows[i].length >= 4 &&
                title.endsWith(rows[i]) &&
                rows[i].length * 2 > title.length;
      }
      if (found) {
        final offset = page - line.number;
        votes[offset] = (votes[offset] ?? 0) + 1;
      }
    }
    if (votes.values.any((count) => count >= 4)) break;
  }
  if (votes.isEmpty) return null;
  return (votes.entries.toList()..sort(
        (a, b) => a.value != b.value
            ? b.value.compareTo(a.value)
            : a.key.abs().compareTo(b.key.abs()),
      ))
      .first
      .key;
}

/// Makes bookmarks of contents lines. Numbers such as 2.1 and the indent give the levels.
List<BookmarkEntry> contentsToBookmarks(
  List<ContentsLine> contents,
  int offset,
  int pageCount,
) {
  final numbered = RegExp(r'^\d+(\.\d+)+\.?\s');
  final lefts = <double>[];
  for (final left in contents.map((line) => line.left).toList()..sort()) {
    if (lefts.isEmpty || left - lefts.last > 5) lefts.add(left);
  }
  final byNumber = contents.any((line) => numbered.hasMatch(line.title));
  int levelOf(ContentsLine line) {
    if (byNumber) {
      final match = numbered.firstMatch(line.title);
      return match == null
          ? 0
          : '.'
                .allMatches(match[0]!.trim().replaceAll(RegExp(r'\.$'), ''))
                .length;
    }
    return math.min(3, lefts.lastIndexWhere((left) => left <= line.left));
  }

  return nestEntries([
    for (final line in contents)
      if (line.number + offset case final page
          when page >= 1 && page <= pageCount)
        (levelOf(line), BookmarkEntry(line.title, page)),
  ]);
}
