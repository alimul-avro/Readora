import 'dart:io';
import 'dart:typed_data';

/// Something in a book that the reader can be told about.
class BookProblem implements Exception {
  const BookProblem(this.message);

  final String message;

  static const protected = BookProblem(
    'This book is protected by its shop (DRM). Readora can\'t open such books.',
  );

  @override
  String toString() => message;
}

/// A picture in a book. Most are only a part of the file, and are read when they are seen.
class Picture {
  const Picture.inFile(
    String this.path,
    this.offset,
    this.length, {
    this.deflated = false,
    this.width,
    this.height,
  }) : bytes = null;

  const Picture.ready(Uint8List this.bytes, {this.width, this.height})
    : path = null,
      offset = 0,
      length = 0,
      deflated = false;

  final String? path;
  final int offset;
  final int length;
  final bool deflated;
  final Uint8List? bytes;

  /// In pixels, when they could be found without decoding the picture.
  final int? width;
  final int? height;

  Future<Uint8List> load() async {
    if (bytes case final bytes?) return bytes;
    final file = await File(path!).open();
    final Uint8List raw;
    try {
      await file.setPosition(offset);
      raw = await file.read(length);
    } finally {
      await file.close();
    }
    return deflated
        ? Uint8List.fromList(ZLibDecoder(raw: true).convert(raw))
        : raw;
  }

  @override
  bool operator ==(Object other) =>
      other is Picture &&
      other.path == path &&
      other.offset == offset &&
      identical(other.bytes, bytes);

  @override
  int get hashCode => Object.hash(path, offset, identityHashCode(bytes));
}

enum BlockKind { text, heading, quote, item, code, picture, rule }

/// How a part of a text looks. The numbers can be added.
abstract final class RunStyle {
  static const int bold = 1,
      italic = 2,
      code = 4,
      above = 8,
      below = 16,
      underline = 32;
}

/// The look of the characters from [start] to [end], and where a tap on them goes.
class Run {
  const Run(this.start, this.end, this.style, [this.link]);

  final int start;
  final int end;
  final int style;
  final String? link;
}

/// A paragraph, a heading or a picture.
class Block {
  const Block(
    this.kind, {
    this.text = '',
    this.runs = const [],
    this.level = 0,
    this.centered = false,
    this.picture,
  });

  final BlockKind kind;
  final String text;
  final List<Run> runs;

  /// Of a heading from 1 to 6, and how far a list item is indented.
  final int level;
  final bool centered;
  final Picture? picture;
}

class ContentsEntry {
  const ContentsEntry(this.title, this.level, this.block);

  final String title;
  final int level;
  final int block;
}

class Book {
  const Book({
    required this.blocks,
    this.title = '',
    this.author = '',
    this.contents = const [],
    this.anchors = const {},
    this.cover,
    this.comic = false,
  });

  final String title;
  final String author;
  final List<Block> blocks;
  final List<ContentsEntry> contents;

  /// Where the links inside the book go.
  final Map<String, int> anchors;
  final Picture? cover;

  /// Only pictures.
  final bool comic;

  /// The title of the chapter that [block] is in.
  String chapterAt(int block) {
    var title = '';
    for (final entry in contents) {
      if (entry.block > block) break;
      title = entry.title;
    }
    return title;
  }
}

/// The kinds of books that can be opened, by the ends of their names.
const bookExtensions = [
  'epub',
  'mobi',
  'azw',
  'azw3',
  'prc',
  'pdb',
  'fb2',
  'fbz',
  'cbz',
  'cbt',
  'cbr',
  'docx',
  'odt',
  'rtf',
  'txt',
  'md',
  'markdown',
  'html',
  'htm',
  'xhtml',
];

const readableExtensions = ['pdf', ...bookExtensions, 'zip'];

String extensionOf(String name) {
  final lower = name.toLowerCase();
  if (lower.endsWith('.fb2.zip')) return 'fbz';
  final dot = lower.lastIndexOf('.');
  return dot < 0 ? '' : lower.substring(dot + 1);
}

/// Whether [name] is that of a book that is not a PDF.
bool isBook(String name) => bookExtensions.contains(extensionOf(name));

/// Whether Readora can show a file of this name.
bool isReadable(String name) => extensionOf(name) == 'pdf' || isBook(name);
