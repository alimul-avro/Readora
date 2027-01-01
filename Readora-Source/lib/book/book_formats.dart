import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'book.dart';
import 'book_files.dart';
import 'book_markup.dart';
import 'mobi.dart';

/// Reads the book at [path]. [name] tells its kind when the path doesn't. Throws a [BookProblem].
Future<Book> openBook(String path, {String? name}) async {
  final shown = name ?? path;
  final book = await Isolate.run(() => readBook(path, shown));
  if (book.blocks.isEmpty) throw const BookProblem('This book is empty.');
  return book;
}

/// Whether the file is a book that isn't a PDF, by its first bytes.
Future<bool> looksLikeBook(String path) async {
  final file = await File(path).open();
  try {
    final head = await file.read(68);
    if (head.length < 68) return false;
    final kind = latin1.decode(head.sublist(60, 68));
    return kind == 'BOOKMOBI' ||
        kind == 'TEXtREAd' ||
        latin1.decode(head).contains('mimetypeapplication/epub');
  } finally {
    await file.close();
  }
}

/// Like [openBook], in the same thread.
Book readBook(String path, String name) {
  final file = PartFile(path);
  try {
    final plainName = name.split(RegExp(r'[/\\]')).last;
    final extension = extensionOf(plainName);
    final head = file.read(0, math.min(file.length, 68));
    bool starts(String text, [int at = 0]) =>
        head.length >= at + text.length &&
        latin1.decode(head.sublist(at, at + text.length)) == text;

    if (starts('BOOKMOBI', 60) || starts('TEXtREAd', 60)) {
      return readMobi(file);
    }
    if (starts('Rar!')) {
      throw const BookProblem(
        'This comic is packed as RAR, which Readora can\'t unpack. Pack it as CBZ (ZIP) instead.',
      );
    }
    if (starts('7z\u00BC\u00AF')) {
      throw const BookProblem(
        'This comic is packed as 7-Zip, which Readora can\'t unpack. Pack it as CBZ (ZIP) instead.',
      );
    }
    if (starts('TPZ') || starts('\u00EADRMION') || starts('CONT')) {
      throw BookProblem.protected;
    }
    if (starts('PK')) return _zipped(ZipBook(file), plainName);
    if (starts('{\\rtf')) return _rtf(latin1.decode(file.readAll()));
    switch (extension) {
      case 'mobi' || 'azw' || 'azw3' || 'prc' || 'pdb':
      case 'epub' || 'docx' || 'odt' || 'cbz' || 'fbz':
        throw const BookProblem('This book is damaged.');
      case 'cbt' || 'cbr':
        final files = readTar(file);
        return _comic(
          files.keys,
          (name) => pictureAt(file, files[name]!.offset, files[name]!.length),
        );
    }
    final text = decodeText(file.readAll());
    return switch (extension) {
      'fb2' => _fictionBook(text),
      'md' || 'markdown' => _markdown(text, path),
      'html' || 'htm' || 'xhtml' => _html(text, path),
      _ => _plain(text),
    };
  } on BookProblem {
    rethrow;
  } on FileSystemException {
    rethrow;
  } catch (_) {
    throw const BookProblem('This book is damaged or of an unknown kind.');
  } finally {
    file.close();
  }
}

Book _zipped(ZipBook zip, String name) {
  if (zip.has('META-INF/container.xml')) return _epub(zip);
  if (zip.has('word/document.xml')) return _word(zip);
  if (zip.has('content.xml')) return _openDocument(zip);
  for (final name in zip.names) {
    if (extensionOf(name) == 'fb2') return _fictionBook(zip.text(name)!);
  }
  return _comic(zip.names, zip.picture);
}

Book _comic(Iterable<String> names, Picture? Function(String name) open) {
  final pages =
      names
          .where(
            (name) =>
                isPictureName(name) &&
                !name.startsWith('__MACOSX') &&
                !name.split('/').last.startsWith('.'),
          )
          .toList()
        ..sort(naturalOrder);
  final blocks = [
    for (final name in pages)
      if (open(name) case final picture?)
        Block(BlockKind.picture, picture: picture),
  ];
  // Folders are chapters.
  final contents = <ContentsEntry>[];
  var last = '';
  for (final (index, name) in pages.indexed) {
    final parts = name.split('/');
    final folder = parts.length < 2 ? '' : parts[parts.length - 2];
    if (folder != last && folder.isNotEmpty) {
      contents.add(ContentsEntry(folder, 0, index));
    }
    last = folder;
  }
  return Book(
    blocks: blocks,
    contents: contents.length > 1 ? contents : const [],
    cover: blocks.firstOrNull?.picture,
    comic: true,
  );
}

/// The address [target], seen from the file [base] in the same book.
String resolvePath(String base, String target) {
  if (target.startsWith('#')) return '$base$target';
  final hash = target.indexOf('#');
  var path = hash < 0 ? target : target.substring(0, hash);
  try {
    path = Uri.decodeFull(path);
  } catch (_) {
    // A percent sign that means itself.
  }
  final parts = path.startsWith('/')
      ? <String>[]
      : (base.split('/')..removeLast());
  for (final part in path.split('/')) {
    if (part == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else if (part != '.' && part.isNotEmpty) {
      parts.add(part);
    }
  }
  return parts.join('/') + (hash < 0 ? '' : target.substring(hash));
}

// EPUB ------------------------------------------------------------------------

Book _epub(ZipBook zip) {
  if (zip.text('META-INF/encryption.xml') case final rules?) {
    var protected = false;
    readMarkup(
      rules,
      onStart: (name, attributes, _) {
        // Fonts are often only scrambled, and they aren't used here.
        if (name == 'encryptionmethod' &&
            !const {
              'http://www.idpf.org/2008/embedding',
              'http://ns.adobe.com/pdf/enc#RC',
            }.contains(attributes['algorithm'])) {
          protected = true;
        }
      },
      onEnd: (_) {},
      onText: (_) {},
    );
    if (protected) throw BookProblem.protected;
  }

  var package = '';
  readMarkup(
    zip.text('META-INF/container.xml')!,
    onStart: (name, attributes, _) {
      if (name == 'rootfile' && package.isEmpty) {
        package = attributes['full-path'] ?? '';
      }
    },
    onEnd: (_) {},
    onText: (_) {},
  );
  final description = zip.text(package);
  if (description == null) throw const BookProblem('This book is damaged.');

  final files = <String, ({String path, String type, String use})>{};
  final order = <String>[];
  var title = '', author = '', within = '', contentsId = '', coverId = '';
  readMarkup(
    description,
    onStart: (name, attributes, _) {
      within = name;
      switch (name) {
        case 'item':
          files[attributes['id'] ?? ''] = (
            path: resolvePath(package, attributes['href'] ?? ''),
            type: attributes['media-type'] ?? '',
            use: attributes['properties'] ?? '',
          );
        case 'itemref':
          order.add(attributes['idref'] ?? '');
        case 'spine':
          contentsId = attributes['toc'] ?? '';
        case 'meta' when attributes['name'] == 'cover':
          coverId = attributes['content'] ?? '';
      }
    },
    onEnd: (_) => within = '',
    onText: (text) {
      final plain = text.trim();
      if (plain.isEmpty) return;
      if (within == 'title' && title.isEmpty) title = plain;
      if (within == 'creator') {
        author = author.isEmpty ? plain : '$author, $plain';
      }
    },
  );

  final out = BookWriter();
  final pictures = <String, Picture?>{};
  Picture? picture(String path) =>
      pictures.putIfAbsent(path, () => zip.picture(path));
  for (final id in order) {
    final file = files[id];
    if (file == null) continue;
    out
      ..end()
      ..anchor(file.path);
    if (file.type.startsWith('image/') && !file.type.contains('svg')) {
      out.picture(picture(file.path));
      continue;
    }
    final text = zip.text(file.path);
    if (text == null) continue;
    writeHtml(
      text,
      out,
      resolve: (address) => resolvePath(file.path, address),
      pictureOf: (attributes) {
        final address = attributes['src'] ?? attributes['href'];
        return address == null || address.startsWith('data:')
            ? null
            : picture(resolvePath(file.path, address));
      },
    );
  }

  int? blockOf(String address) =>
      out.anchors[address] ?? out.anchors[address.split('#').first];
  final guide = files.values
      .where((file) => file.use.split(' ').contains('nav'))
      .firstOrNull;
  var contents = const <ContentsEntry>[];
  if (guide != null) {
    contents = _epubNavigation(zip.text(guide.path) ?? '', guide.path, blockOf);
  }
  if (contents.isEmpty) {
    final list =
        files[contentsId] ??
        files.values.where((file) => file.type.contains('dtbncx')).firstOrNull;
    if (list != null) {
      contents = _epubList(zip.text(list.path) ?? '', list.path, blockOf);
    }
  }
  final cover =
      files[coverId] ??
      files.values
          .where((file) => file.use.contains('cover-image'))
          .firstOrNull;
  return Book(
    title: title,
    author: author,
    blocks: out.blocks,
    contents: contents.isEmpty ? out.contents() : contents,
    anchors: out.anchors,
    cover: cover != null && cover.type.startsWith('image/')
        ? picture(cover.path)
        : _firstPicture(out.blocks),
  );
}

Picture? _firstPicture(List<Block> blocks) =>
    blocks.take(6).map((block) => block.picture).nonNulls.firstOrNull;

/// The contents of EPUB 3.
List<ContentsEntry> _epubNavigation(
  String source,
  String path,
  int? Function(String address) blockOf,
) {
  final result = <ContentsEntry>[];
  var inside = false, depth = 0;
  String? target;
  final title = StringBuffer();
  readMarkup(
    source,
    onStart: (name, attributes, _) {
      if (name == 'nav') {
        inside = (attributes['type'] ?? 'toc').split(' ').contains('toc');
        depth = 0;
      }
      if (name == 'ol') depth++;
      if (name == 'a' && inside) {
        target = attributes['href'];
        title.clear();
      }
    },
    onEnd: (name) {
      if (name == 'nav') inside = false;
      if (name == 'ol') depth--;
      if (name == 'a' && target != null) {
        if (blockOf(resolvePath(path, target!)) case final block?) {
          result.add(
            ContentsEntry(
              _line(title.toString()),
              math.max(0, depth - 1),
              block,
            ),
          );
        }
        target = null;
      }
    },
    onText: (text) {
      if (target != null) title.write(text);
    },
  );
  return result;
}

String _line(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// The contents of EPUB 2.
List<ContentsEntry> _epubList(
  String source,
  String path,
  int? Function(String address) blockOf,
) {
  final result = <ContentsEntry>[];
  var depth = -1, inText = false;
  var title = '';
  readMarkup(
    source,
    onStart: (name, attributes, _) {
      switch (name) {
        case 'navpoint':
          depth++;
          title = '';
        case 'text':
          inText = depth >= 0;
        case 'content' when depth >= 0:
          final address = attributes['src'];
          if (address == null) return;
          if (blockOf(resolvePath(path, address)) case final block?) {
            result.add(ContentsEntry(_line(title), depth, block));
          }
      }
    },
    onEnd: (name) {
      if (name == 'navpoint') depth--;
      if (name == 'text') inText = false;
    },
    onText: (text) {
      if (inText) title += text;
    },
  );
  return result;
}

// FB2 -------------------------------------------------------------------------

Book _fictionBook(String source) {
  final pictures = <String, Picture>{};
  // Pictures come last in the file but are needed first.
  for (final match in RegExp(
    r'<binary\b([^>]*)>([^<]*)</binary>',
    caseSensitive: false,
  ).allMatches(source)) {
    final id = RegExp('id\\s*=\\s*["\']([^"\']*)').firstMatch(match[1]!)?[1];
    if (id == null) continue;
    try {
      final bytes = base64.decode(
        base64.normalize(match[2]!.replaceAll(RegExp(r'\s+'), '')),
      );
      final size = sizeOfPicture(bytes);
      pictures[id] = Picture.ready(bytes, width: size?.$1, height: size?.$2);
    } on FormatException {
      continue;
    }
  }
  final end = source.indexOf('<binary');
  final out = BookWriter();
  final open = <String>[];
  final links = <String?>[];
  var title = '', author = '';
  Picture? cover;
  bool inside(String name) => open.contains(name);

  void shape() {
    final depth = open.where((name) => name == 'section').length;
    out
      ..centered = false
      ..level = 0
      ..kind = BlockKind.text;
    if (inside('title')) {
      out
        ..kind = BlockKind.heading
        ..level = (depth + 1).clamp(1, 6);
    } else if (inside('subtitle')) {
      out
        ..kind = BlockKind.heading
        ..level = 5;
    } else if (inside('epigraph') ||
        inside('cite') ||
        inside('annotation') ||
        inside('poem')) {
      out.kind = BlockKind.quote;
    }
  }

  readMarkup(
    end < 0 ? source : source.substring(0, end),
    onStart: (name, attributes, closed) {
      if (name == 'image') {
        final id = (attributes['href'] ?? '').replaceFirst('#', '');
        final picture = pictures[id];
        if (inside('coverpage')) cover = picture;
        out.picture(picture);
        return;
      }
      if (name == 'empty-line') {
        out.end();
        return;
      }
      if (const {
        'p',
        'v',
        'section',
        'title',
        'subtitle',
        'text-author',
      }.contains(name)) {
        // A title of several lines stays one heading.
        if (inside('title') && name == 'p') {
          out.breakLine();
        } else {
          out.end();
        }
      }
      if (attributes['id'] case final id?) out.anchor('#$id');
      if (name == 'a' && !closed) links.add(attributes['href']);
      if (!closed) open.add(name);
      if (!inside('title') || name == 'title') shape();
    },
    onEnd: (name) {
      if (name == 'a' && links.isNotEmpty) links.removeLast();
      final at = open.lastIndexOf(name);
      if (const {
                'p',
                'v',
                'section',
                'subtitle',
                'text-author',
              }.contains(name) &&
              !inside('title') ||
          name == 'title') {
        out.end();
      }
      if (at >= 0) open.removeRange(at, open.length);
      shape();
    },
    onText: (text) {
      if (inside('description')) {
        if (!inside('title-info')) return;
        final plain = text.trim();
        if (plain.isEmpty) return;
        if (open.last == 'book-title') title = plain;
        if (inside('author') && open.last.endsWith('-name')) {
          author = '$author $plain'.trim();
        }
        if (!inside('annotation')) return;
      }
      if (!inside('p') && !inside('v') && text.trim().isEmpty) return;
      out.add(
        text,
        style:
            (inside('strong') ? RunStyle.bold : 0) |
            (inside('emphasis') ? RunStyle.italic : 0) |
            (inside('code') ? RunStyle.code : 0) |
            (inside('sup') ? RunStyle.above : 0) |
            (inside('sub') ? RunStyle.below : 0),
        link: links.lastOrNull,
      );
    },
  );
  out.end();
  return Book(
    title: title,
    author: author,
    blocks: out.blocks,
    contents: out.contents(),
    anchors: out.anchors,
    cover: cover ?? _firstPicture(out.blocks),
  );
}

// Word and OpenDocument -------------------------------------------------------

Book _word(ZipBook zip) {
  final targets = <String, String>{};
  readMarkup(
    zip.text('word/_rels/document.xml.rels') ?? '',
    onStart: (name, attributes, _) {
      if (name == 'relationship') {
        targets[attributes['id'] ?? ''] = attributes['target'] ?? '';
      }
    },
    onEnd: (_) {},
    onText: (_) {},
  );
  final out = BookWriter();
  var style = 0, inText = false, cells = 0;
  String? link;
  bool isOn(Attributes attributes) =>
      !const {'0', 'false', 'none'}.contains(attributes['val']);
  readMarkup(
    zip.text('word/document.xml')!,
    onStart: (name, attributes, closed) {
      switch (name) {
        case 'p':
          if (cells == 0) out.end();
          if (!closed && cells == 0) {
            out
              ..kind = BlockKind.text
              ..level = 0
              ..centered = false;
          }
        case 'pstyle' when cells == 0:
          final named = (attributes['val'] ?? '').toLowerCase();
          final level = RegExp(r'^heading(\d)').firstMatch(named)?[1];
          if (named == 'title' || level != null) {
            out
              ..kind = BlockKind.heading
              ..level = int.parse(level ?? '1').clamp(1, 6);
          } else if (named.contains('quote')) {
            out.kind = BlockKind.quote;
          }
        case 'outlinelvl' when cells == 0:
          final level = int.tryParse(attributes['val'] ?? '') ?? 9;
          if (level < 6) {
            out
              ..kind = BlockKind.heading
              ..level = level + 1;
          }
        case 'numpr' when out.kind == BlockKind.text && cells == 0:
          out
            ..kind = BlockKind.item
            ..before = '• ';
        case 'ilvl' when out.kind == BlockKind.item:
          out.level = int.tryParse(attributes['val'] ?? '') ?? 0;
        case 'jc' when cells == 0:
          out.centered = attributes['val'] == 'center';
        case 'r':
          style = 0;
        case 'b' when isOn(attributes):
          style |= RunStyle.bold;
        case 'i' when isOn(attributes):
          style |= RunStyle.italic;
        case 'u' when isOn(attributes):
          style |= RunStyle.underline;
        case 'vertalign':
          style |= switch (attributes['val']) {
            'superscript' => RunStyle.above,
            'subscript' => RunStyle.below,
            _ => 0,
          };
        case 't':
          inText = !closed;
        case 'tab' when attributes.isEmpty:
          out.add('\t', keepSpaces: true);
        case 'br' || 'cr':
          out.breakLine();
        case 'hyperlink':
          link = attributes['anchor'] != null
              ? '#${attributes['anchor']}'
              : targets[attributes['id']];
        case 'bookmarkstart':
          if (attributes['name'] case final name?) out.anchor('#$name');
        case 'blip':
          if (targets[attributes['embed']] case final target?) {
            final path = resolvePath('word/document.xml', target);
            if (isPictureName(path)) out.picture(zip.picture(path));
          }
        case 'tr':
          out.end();
          out.kind = BlockKind.text;
        case 'tc':
          if (!out.isEmpty) out.add('   ', keepSpaces: true);
          cells++;
      }
    },
    onEnd: (name) {
      switch (name) {
        case 't':
          inText = false;
        case 'hyperlink':
          link = null;
        case 'tc':
          cells = math.max(0, cells - 1);
        case 'p' when cells == 0:
        case 'tr':
          out
            ..end()
            ..before = '';
        case 'p':
          out.add(' ');
      }
    },
    onText: (text) {
      if (inText) out.add(text, style: style, link: link, keepSpaces: true);
    },
  );
  out.end();
  return _written(out, zip.text('docProps/core.xml'));
}

/// A document with its title and author from [properties].
Book _written(BookWriter out, String? properties) {
  var title = '', author = '', within = '';
  readMarkup(
    properties ?? '',
    onStart: (name, _, _) => within = name,
    onEnd: (_) => within = '',
    onText: (text) {
      if (within == 'title') title = text.trim();
      if (within == 'creator') author = text.trim();
    },
  );
  return Book(
    title: title,
    author: author,
    blocks: out.blocks,
    contents: out.contents(),
    anchors: out.anchors,
    cover: _firstPicture(out.blocks),
  );
}

Book _openDocument(ZipBook zip) {
  final looks = <String, int>{};
  final out = BookWriter();
  final spans = <int>[];
  final links = <String?>[];
  var lists = 0, body = false, named = '', hidden = 0;
  readMarkup(
    zip.text('content.xml')!,
    onStart: (name, attributes, closed) {
      switch (name) {
        case 'body':
          body = true;
        case 'style':
          named = attributes['name'] ?? '';
        case 'text-properties' when !body:
          looks[named] =
              (attributes['font-weight'] == 'bold' ? RunStyle.bold : 0) |
              (attributes['font-style'] == 'italic' ? RunStyle.italic : 0);
        case 'tracked-changes' || 'note-body' || 'annotation' when !closed:
          hidden++;
        case 'h':
          out
            ..end()
            ..kind = BlockKind.heading
            ..level = (int.tryParse(attributes['outline-level'] ?? '') ?? 1)
                .clamp(1, 6);
        case 'p' when hidden == 0:
          out
            ..end()
            ..kind = lists > 0 ? BlockKind.item : BlockKind.text
            ..level = math.max(0, lists - 1);
          if (!closed) spans.add(looks[attributes['style-name']] ?? 0);
        case 'list' when !closed:
          lists++;
        case 'list-item':
          out.before = '• ';
        case 'span' when !closed:
          spans.add(looks[attributes['style-name']] ?? 0);
        case 'a' when !closed:
          links.add(attributes['href']);
        case 'bookmark' || 'bookmark-start':
          if (attributes['name'] case final name?) out.anchor('#$name');
        case 's' when body:
          out.add(
            ' ' * (int.tryParse(attributes['c'] ?? '') ?? 1).clamp(1, 80),
            keepSpaces: true,
          );
        case 'tab' when body:
          out.add('\t', keepSpaces: true);
        case 'line-break':
          out.breakLine();
        case 'image':
          final path = attributes['href'] ?? '';
          if (isPictureName(path)) out.picture(zip.picture(path));
      }
    },
    onEnd: (name) {
      switch (name) {
        case 'tracked-changes' || 'note-body' || 'annotation':
          hidden = math.max(0, hidden - 1);
        case 'h':
          out.end();
        case 'p' when hidden == 0:
          out.end();
          if (spans.isNotEmpty) spans.removeLast();
        case 'span' when spans.isNotEmpty:
          spans.removeLast();
        case 'a' when links.isNotEmpty:
          links.removeLast();
        case 'list':
          lists = math.max(0, lists - 1);
          out.before = '';
      }
    },
    onText: (text) {
      if (!body || hidden > 0) return;
      out.add(
        text,
        style: spans.fold(0, (sum, style) => sum | style),
        link: links.lastOrNull,
      );
    },
  );
  out.end();
  return _written(out, zip.text('meta.xml'));
}

// Text ------------------------------------------------------------------------

final _chapter = RegExp(
  r'^(chapter|part|book|prologue|epilogue|introduction|preface|অধ্যায়|পর্ব|পরিচ্ছেদ|ভূমিকা)(?![\p{L}\p{M}]).{0,60}$',
  caseSensitive: false,
  unicode: true,
);

Book _plain(String source) {
  final text = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = text.split('\n');
  final lengths = [
    for (final line in lines)
      if (line.trim().isNotEmpty) line.length,
  ]..sort();
  final blank = lines.length - lengths.length;
  // Lines that end because the paper did are put together again.
  final wrapped =
      lengths.isNotEmpty &&
      blank > lines.length / 40 &&
      lengths[lengths.length ~/ 2] > 45 &&
      lengths[lengths.length * 9 ~/ 10] < 100;
  final out = BookWriter();
  void add(String paragraph) {
    final plain = paragraph.trim();
    if (plain.isEmpty) return;
    if (RegExp(r'^[*\-_=\s#~]{3,}$').hasMatch(plain)) {
      out.rule();
      return;
    }
    final heading =
        plain.length < 80 &&
        _chapter.hasMatch(plain) &&
        (plain.length < 15 || !RegExp(r'[.,;:!?।]$').hasMatch(plain));
    out
      ..kind = heading ? BlockKind.heading : BlockKind.text
      ..level = heading ? 2 : 0
      ..add(paragraph.trimRight(), keepSpaces: true)
      ..end();
  }

  if (wrapped) {
    for (final part in text.split(RegExp(r'\n\s*\n'))) {
      add(part.replaceAll(RegExp(r'\s*\n\s*'), ' '));
    }
  } else {
    lines.forEach(add);
  }
  return Book(blocks: out.blocks, contents: out.contents());
}

/// Pictures beside the file [path]. Nothing outside its folder is read.
Picture? Function(String address) _beside(String path) {
  final folder = File(path).parent.path;
  return (address) {
    if (address.contains(':') ||
        address.contains('..') ||
        !isPictureName(address)) {
      return null;
    }
    try {
      final file = PartFile(
        '$folder${Platform.pathSeparator}${Uri.decodeFull(address)}',
      );
      try {
        return pictureAt(file, 0, file.length);
      } finally {
        file.close();
      }
    } catch (_) {
      return null;
    }
  };
}

Book _html(String source, String path) {
  final out = BookWriter();
  final picture = _beside(path);
  final title = writeHtml(
    source,
    out,
    pictureOf: (attributes) => picture(attributes['src'] ?? ''),
  );
  return Book(
    title: title,
    blocks: out.blocks,
    contents: out.contents(),
    anchors: out.anchors,
  );
}

Book _markdown(String source, String path) {
  final picture = _beside(path);
  final out = BookWriter();
  final paragraph = <String>[];
  void flush() {
    if (paragraph.isEmpty) return;
    _inline(paragraph.join(' '), out, picture);
    paragraph.clear();
    out.end();
  }

  void plain() => out
    ..kind = BlockKind.text
    ..level = 0;
  var code = false;
  for (final line in source.replaceAll('\r\n', '\n').split('\n')) {
    final trimmed = line.trim();
    if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      flush();
      out.end();
      code = !code;
      plain();
      if (code) out.kind = BlockKind.code;
      continue;
    }
    if (code) {
      out.add('$line\n', keepSpaces: true);
      continue;
    }
    if (trimmed.isEmpty) {
      flush();
      plain();
      continue;
    }
    if (RegExp(r'^(#{1,6})\s+(.*?)\s*#*$').firstMatch(trimmed)
        case final match?) {
      flush();
      out
        ..kind = BlockKind.heading
        ..level = match[1]!.length;
      // The address that other programs give a heading.
      out.anchor(
        '#${match[2]!.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}\s\-]', unicode: true), '').replaceAll(' ', '-')}',
      );
      paragraph.add(match[2]!);
      flush();
      plain();
      continue;
    }
    if (paragraph.isNotEmpty && RegExp(r'^(=+|-+)$').hasMatch(trimmed)) {
      out
        ..kind = BlockKind.heading
        ..level = trimmed.startsWith('=') ? 1 : 2;
      flush();
      plain();
      continue;
    }
    if (RegExp(r'^([-*_]\s*){3,}$').hasMatch(trimmed)) {
      flush();
      out.rule();
      continue;
    }
    if (RegExp(r'^(\s*)([-*+]|\d+[.)])\s+(.*)$').firstMatch(line)
        case final match?) {
      flush();
      out
        ..kind = BlockKind.item
        ..level = (match[1]!.replaceAll('\t', '    ').length ~/ 2).clamp(0, 6)
        ..before = match[2]!.length > 1 ? '${match[2]} ' : '• ';
      paragraph.add(match[3]!);
      continue;
    }
    if (trimmed.startsWith('>')) {
      if (out.kind != BlockKind.quote) flush();
      out.kind = BlockKind.quote;
      paragraph.add(trimmed.replaceFirst(RegExp(r'^[>\s]+'), ''));
      continue;
    }
    if (trimmed.startsWith('|')) {
      flush();
      if (RegExp(r'^[|\s:-]+$').hasMatch(trimmed)) continue;
      paragraph.add(
        trimmed.split('|').where((cell) => cell.isNotEmpty).join('   '),
      );
      flush();
      continue;
    }
    paragraph.add(line.endsWith('  ') ? '$trimmed\n' : trimmed);
  }
  flush();
  out.end();
  return Book(
    blocks: out.blocks,
    contents: out.contents(),
    anchors: out.anchors,
  );
}

final _marked = RegExp(
  r'!\[([^\]]*)\]\(([^)\s]+)[^)]*\)|\[([^\]]+)\]\(([^)\s]+)[^)]*\)|`([^`]+)`|(\*\*|__)(.+?)\6|(?<![\w*])([*_])(?=\S)(.+?)\8(?![\w*])|<(https?:[^>]+)>',
);

/// Bold, italic, code, links and pictures in a line of Markdown.
void _inline(
  String text,
  BookWriter out,
  Picture? Function(String address) picture, [
  int style = 0,
  String? link,
]) {
  void plain(String part) {
    final lines = part
        .replaceAllMapped(RegExp(r'\\([\\`*_{}\[\]()#+\-.!>|])'), (m) => m[1]!)
        .split('\n');
    for (final (index, line) in lines.indexed) {
      if (index > 0) out.breakLine();
      out.add(unescape(line), style: style, link: link);
    }
  }

  var last = 0;
  for (final match in _marked.allMatches(text)) {
    if (match.start > 0 && text[match.start - 1] == '\\') continue;
    plain(text.substring(last, match.start));
    last = match.end;
    if (match[2] case final address?) {
      out.picture(picture(address));
    } else if (match[4] case final address?) {
      _inline(match[3]!, out, picture, style, address);
    } else if (match[5] case final code?) {
      out.add(code, style: style | RunStyle.code, link: link);
    } else if (match[7] case final bold?) {
      _inline(bold, out, picture, style | RunStyle.bold, link);
    } else if (match[9] case final italic?) {
      _inline(italic, out, picture, style | RunStyle.italic, link);
    } else if (match[10] case final address?) {
      out.add(address, style: style, link: address);
    }
  }
  plain(text.substring(last));
}

Book _rtf(String source) {
  const hidden = {
    'fonttbl', 'colortbl', 'stylesheet', 'info', 'pict', 'header', 'footer', //
    'headerl', 'headerr', 'footerl', 'footerr', 'listtable', 'themedata',
    'listoverridetable', 'generator', 'datastore', 'xmlnstbl', 'object',
  };
  const signs = {
    'emdash': '—', 'endash': '–', 'lquote': '‘', 'rquote': '’', //
    'ldblquote': '“', 'rdblquote': '”', 'bullet': '•', 'tab': '\t',
  };
  final token = RegExp(
    r"\\([a-zA-Z]+)(-?\d+)? ?|\\'([0-9a-fA-F]{2})|\\([^a-zA-Z])|([{}])|[\r\n]+|([^\\{}\r\n]+)",
  );
  final out = BookWriter();
  final groups = <(int, bool, int)>[];
  var style = 0, skip = false, after = 1, drop = 0;
  var cyrillic = false;
  void write(String text) {
    if (skip) return;
    out.add(text, style: style, keepSpaces: true);
  }

  for (final match in token.allMatches(source)) {
    if (match[5] case final brace?) {
      drop = 0;
      if (brace == '{') {
        groups.add((style, skip, after));
      } else if (groups.isNotEmpty) {
        (style, skip, after) = groups.removeLast();
      }
    } else if (match[3] case final code?) {
      if (drop > 0) {
        drop--;
      } else {
        write(decodeWindows([int.parse(code, radix: 16)], cyrillic: cyrillic));
      }
    } else if (match[4] case final sign?) {
      if (sign == '*') skip = true;
      if (sign == '~') write('\u00A0');
      if (sign == '_') write('-');
      if (const {'\\', '{', '}'}.contains(sign)) write(sign);
    } else if (match[6] case final text?) {
      final left = math.min(drop, text.length);
      drop -= left;
      write(text.substring(left));
    } else if (match[1] case final word?) {
      final number = int.tryParse(match[2] ?? '');
      if (hidden.contains(word)) skip = true;
      if (signs[word] case final sign?) write(sign);
      switch (word) {
        case 'ansicpg':
          cyrillic = number == 1251;
        case 'u' when number != null:
          write(String.fromCharCode(number < 0 ? number + 65536 : number));
          drop = after;
        case 'uc':
          after = number ?? 1;
        case 'b' || 'i' || 'ul':
          final bit = switch (word) {
            'b' => RunStyle.bold,
            'i' => RunStyle.italic,
            _ => RunStyle.underline,
          };
          style = number == 0 ? style & ~bit : style | bit;
        case 'ulnone':
          style &= ~RunStyle.underline;
        case 'plain':
          style = 0;
        case 'par' || 'sect' || 'page' || 'row' when !skip:
          out.end();
        case 'cell' when !skip:
          write('   ');
        case 'line' when !skip:
          out.breakLine();
        case 'pard' when !skip:
          out
            ..centered = false
            ..kind = BlockKind.text
            ..level = 0;
        case 'qc' when !skip:
          out.centered = true;
        case 'outlinelevel' when !skip && number != null && number < 6:
          out
            ..kind = BlockKind.heading
            ..level = number + 1;
      }
    }
  }
  out.end();
  return Book(blocks: out.blocks, contents: out.contents());
}
