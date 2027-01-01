import 'dart:convert';

/// A bookmark in a book.
class BookPlace {
  const BookPlace(this.title, this.block);

  final String title;
  final int block;
}

/// A highlight in a book, maybe with a note. One over several paragraphs has a part in each.
class BookMark {
  const BookMark({
    required this.id,
    required this.block,
    required this.start,
    required this.end,
    required this.color,
    this.note = '',
  });

  /// The same for all parts.
  final int id;
  final int block;
  final int start;
  final int end;
  final int color;
  final String note;

  BookMark changed({int? color, String? note}) => BookMark(
    id: id,
    block: block,
    start: start,
    end: end,
    color: color ?? this.color,
    note: note ?? this.note,
  );
}

/// The place, the bookmarks and the highlights of a book. They are kept in Readora, as the file of
/// a book has no room for them.
class BookNotes {
  BookNotes({
    this.block = 0,
    this.down = 0,
    List<BookPlace>? places,
    List<BookMark>? marks,
  }) : places = places ?? [],
       marks = marks ?? [];

  /// The first visible paragraph, and how much of it is above the screen.
  int block;
  double down;
  List<BookPlace> places;
  List<BookMark> marks;

  /// Goes with the entry in the library when that is moved, removed or backed up.
  static String settingKey(String id) => 'view:$id';

  String encode() => jsonEncode({
    'book': [block, (down * 1000).round() / 1000],
    'places': [
      for (final place in places) [place.title, place.block],
    ],
    'marks': [
      for (final mark in marks)
        [mark.id, mark.block, mark.start, mark.end, mark.color, mark.note],
    ],
  });

  /// Takes what [encode] returned, for a book of [blocks] paragraphs.
  factory BookNotes.decode(String? raw, int blocks) {
    final notes = BookNotes();
    try {
      final all = jsonDecode(raw ?? '{}');
      if (all is! Map) return notes;
      if (all['book'] case [final int block, final num down]) {
        notes
          ..block = block.clamp(0, blocks - 1)
          ..down = down.toDouble().clamp(0, 1);
      }
      if (all['places'] case final List<Object?> places) {
        for (final place in places) {
          if (place case [final String title, final int block]
              when block >= 0 && block < blocks) {
            notes.places.add(BookPlace(title, block));
          }
        }
      }
      if (all['marks'] case final List<Object?> marks) {
        for (final mark in marks) {
          if (mark
              case [
                final int id,
                final int block,
                final int start,
                final int end,
                final int color,
                final String note,
              ]
              when block >= 0 && block < blocks && start >= 0 && start < end) {
            notes.marks.add(
              BookMark(
                id: id,
                block: block,
                start: start,
                end: end,
                color: color,
                note: note,
              ),
            );
          }
        }
      }
    } on FormatException {
      // Nothing that can be used.
    }
    return notes;
  }
}
