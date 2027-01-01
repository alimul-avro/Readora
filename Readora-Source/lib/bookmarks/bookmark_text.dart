/// A bookmark with the bookmarks below it, as read from a text file or found in the text.
class BookmarkEntry {
  BookmarkEntry(this.title, this.page, [List<BookmarkEntry>? children])
    : children = children ?? [];

  final String title;

  /// One-based.
  final int page;
  final List<BookmarkEntry> children;
}

int countEntries(List<BookmarkEntry> entries) =>
    entries.fold(0, (sum, entry) => sum + 1 + countEntries(entry.children));

/// Puts entries below each other by level. A level that was skipped counts as the next one.
List<BookmarkEntry> nestEntries(Iterable<(int, BookmarkEntry)> entries) {
  final roots = <BookmarkEntry>[];
  final open = <(int, BookmarkEntry)>[];
  for (final (level, entry) in entries) {
    while (open.isNotEmpty && open.last.$1 >= level) {
      open.removeLast();
    }
    (open.isEmpty ? roots : open.last.$2.children).add(entry);
    open.add((level, entry));
  }
  return roots;
}

/// One bookmark per line: a tab for each level, the title, a tab and the page number.
String bookmarksToText(List<BookmarkEntry> entries) {
  final text = StringBuffer();
  void write(List<BookmarkEntry> entries, int level) {
    for (final entry in entries) {
      final title = entry.title.replaceAll(RegExp(r'\s+'), ' ').trim();
      text.write('${'\t' * level}$title\t${entry.page}\r\n');
      write(entry.children, level + 1);
    }
  }

  write(entries, 0);
  return text.toString();
}

/// Reads [bookmarksToText], and also lists that people type: levels may be spaces, and the page
/// may come after a tab, a slash, a comma, dots or spaces. Throws a [FormatException] that names
/// the line when one has no page of the document.
List<BookmarkEntry> bookmarksFromText(String text, int pageCount) {
  final lines = text.replaceFirst('\uFEFF', '').split(RegExp(r'\r\n?|\n'));
  final entries = <(int, BookmarkEntry)>[];
  for (final (index, line) in lines.indexed) {
    if (line.trim().isEmpty) continue;
    final match = RegExp(
      r'^([ \t]*)(.*?)(?:\s*[\t/,|]\s*|\s*\.{2,}\s*|\s+)(\d{1,6})\s*$',
    ).firstMatch(line);
    final title = match?[2]?.trim() ?? '';
    final page = int.tryParse(match?[3] ?? '');
    if (title.isEmpty || page == null) {
      throw FormatException('Line ${index + 1} has no title and page number.');
    }
    if (page < 1 || page > pageCount) {
      throw FormatException('Line ${index + 1}: this PDF has no page $page.');
    }
    final indent = match![1]!.replaceAll('\t', '    ').length;
    entries.add((indent, BookmarkEntry(title, page)));
  }
  return nestEntries(entries);
}
