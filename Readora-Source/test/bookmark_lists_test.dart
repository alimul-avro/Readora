import 'package:flutter_test/flutter_test.dart';
import 'package:readora/bookmarks/bookmark_text.dart';
import 'package:readora/bookmarks/heading_finder.dart';

String show(List<BookmarkEntry> entries) =>
    entries.map((e) => '${e.title}@${e.page}[${show(e.children)}]').join(',');

void main() {
  test('exported bookmarks can be imported again', () {
    final entries = [
      BookmarkEntry('অধ্যায় ১', 1, [
        BookmarkEntry('Part 2, page 3', 4),
        BookmarkEntry('A', 5, [BookmarkEntry('B', 6)]),
      ]),
      BookmarkEntry('End', 9),
    ];
    final text = bookmarksToText(entries);
    expect(show(bookmarksFromText(text, 9)), show(entries));
    expect(countEntries(entries), 5);
  });

  test('typed lists are understood', () {
    final entries = bookmarksFromText(
      '\uFEFFIntro 1\n\n  First steps ..... 2\n  More / 3\nChapter 2 | 4\n',
      10,
    );
    expect(show(entries), 'Intro@1[First steps@2[],More@3[]],Chapter 2@4[]');
  });

  test('a line without a page of the PDF is named', () {
    expect(
      () => bookmarksFromText('One 1\nTwo', 5),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('2'),
        ),
      ),
    );
    expect(() => bookmarksFromText('One 6', 5), throwsFormatException);
    expect(() => bookmarksFromText('One 0', 5), throwsFormatException);
  });

  test('large lines become headings by size', () {
    const body = (
      text: 'Some usual text that goes on for a whole line.',
      size: 7.0,
    );
    List<TextLine> page(List<TextLine> headings) => [
      (text: 'Name of the Book', size: 9.0),
      for (final heading in headings) ...[heading, body, body, body],
    ];
    final pages = [
      page([(text: 'Chapter 1', size: 17.0)]),
      page([(text: 'A long title of', size: 12.0)]),
      page([
        (text: 'Chapter 2', size: 17.1),
        (text: 'Details', size: 12.1),
        (text: '42', size: 20),
      ]),
      for (var i = 0; i < 20; i++) page([]),
    ];
    expect(
      show(findHeadings(pages)),
      'Chapter 1@1[A long title of@2[]],Chapter 2@3[Details@3[]]',
    );
    expect(
      findHeadings([
        [body, body],
      ]),
      isEmpty,
    );
    expect(findHeadings([]), isEmpty);
  });

  test('a heading of two lines is one bookmark', () {
    const body = (
      text: 'Some usual text that goes on for a whole line.',
      size: 7.0,
    );
    expect(
      show(
        findHeadings([
          [(text: 'The Long', size: 14), (text: 'Way Home', size: 14), body],
        ]),
      ),
      'The Long Way Home@1[]',
    );
  });
}
