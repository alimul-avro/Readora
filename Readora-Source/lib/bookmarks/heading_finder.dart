import 'dart:math' as math;

import 'package:pdfrx/pdfrx.dart' show PdfPageText;

import 'bookmark_text.dart';

/// A line of a page and the height of its tallest character.
typedef TextLine = ({String text, double size});

/// Finds the headings of a document: short lines in letters that are clearly larger than the
/// text. The larger the letters, the higher the level. [pages] has the lines of each page.
List<BookmarkEntry> findHeadings(List<List<TextLine>> pages) {
  // The size that most characters have is the size of the text.
  final characters = <int, int>{};
  for (final line in pages.expand((lines) => lines)) {
    final size = (line.size * 2).round();
    characters[size] = (characters[size] ?? 0) + line.text.length;
  }
  if (characters.isEmpty) return [];
  final body =
      characters.entries.reduce((a, b) => b.value > a.value ? b : a).key / 2;

  final found = <({int page, String text, double size})>[];
  for (final (index, lines) in pages.indexed) {
    TextLine? last;
    for (final line in lines) {
      final text = line.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      final large =
          line.size >= body * 1.18 &&
          text.length <= 120 &&
          RegExp(r'\p{L}{2}|\p{L}\p{M}', unicode: true).hasMatch(text) &&
          !RegExp(r'\.{3,}|(\. ){3,}').hasMatch(text);
      if (!large) {
        last = null;
        continue;
      }
      // A heading may take more than one line.
      if (last != null &&
          (last.size - line.size).abs() < line.size * .04 &&
          found.last.text.length + text.length < 160) {
        final before = found.removeLast();
        found.add((
          page: before.page,
          text: '${before.text} $text',
          size: before.size,
        ));
      } else {
        found.add((page: index + 1, text: text, size: line.size));
      }
      last = line;
    }
  }

  // The same line on many pages is the head of the page.
  String same(String text) => text.replaceAll(RegExp(r'\d+'), '').toLowerCase();
  final times = <String, int>{};
  for (final heading in found) {
    times[same(heading.text)] = (times[same(heading.text)] ?? 0) + 1;
  }
  found.removeWhere(
    (heading) =>
        times[same(heading.text)]! > math.max(3, pages.length ~/ 10) &&
        !RegExp(r'\d').hasMatch(heading.text),
  );

  // Sizes that hardly differ are one level. Three levels are enough to find one's way.
  final levels = <double>[];
  for (final size
      in found.map((heading) => heading.size).toList()
        ..sort((a, b) => b.compareTo(a))) {
    if (levels.isEmpty || size < levels.last * .93) levels.add(size);
  }
  var count = math.min(levels.length, 3);
  int levelOf(double size) =>
      levels.lastIndexWhere((level) => size <= level * 1.0001);
  int kept() => found.where((h) => levelOf(h.size) < count).length;
  while (count > 1 && kept() > 1000) {
    count--;
  }
  return nestEntries([
    for (final heading in found)
      if (levelOf(heading.size) < count)
        (levelOf(heading.size), BookmarkEntry(heading.text, heading.page)),
  ]);
}

/// The heading that a page is about, or null when it has none.
String? headingOfPage(List<TextLine> lines) {
  final headings = findHeadings([lines]);
  if (headings.isEmpty) return null;
  final title = headings.first.title;
  return title.length > 80 ? '${title.substring(0, 80).trim()}…' : title;
}

/// The lines of a page with the height of their letters. Letters that are always higher or
/// lower than others don't count, so that lines of the same font get the same size.
List<TextLine> linesOfPage(PdfPageText page) {
  final lines = <TextLine>[];
  final text = page.fullText;
  final usual = RegExp(r'[\p{L}\p{N}]', unicode: true);
  final unusual = RegExp('[jJQ\u00C0-\u024F\u1E00-\u1EFF]');
  var start = 0;
  while (start < text.length) {
    var end = text.indexOf('\n', start);
    if (end < 0) end = text.length;
    var size = 0.0, other = 0.0;
    for (var i = start; i < end && i < page.charRects.length; i++) {
      final height = page.charRects[i].height;
      if (!usual.hasMatch(text[i])) continue;
      if (unusual.hasMatch(text[i])) {
        other = math.max(other, height);
      } else {
        size = math.max(size, height);
      }
    }
    if (size == 0) size = other;
    if (size > 0) lines.add((text: text.substring(start, end), size: size));
    start = end + 1;
  }
  return lines;
}
