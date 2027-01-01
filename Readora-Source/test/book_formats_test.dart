import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:readora/book/book.dart';
import 'package:readora/book/book_formats.dart';

late Directory _dir;

/// Makes a ZIP. Every second file is packed.
Uint8List zip(Map<String, Object> files) {
  final out = BytesBuilder(), list = BytesBuilder();
  var number = 0;
  Uint8List numbers(List<(int, int)> values) {
    final bytes = BytesBuilder();
    for (final (value, size) in values) {
      for (var i = 0; i < size; i++) {
        bytes.addByte(value >> (8 * i) & 0xFF);
      }
    }
    return bytes.takeBytes();
  }

  files.forEach((name, content) {
    final plain = content is String
        ? utf8.encode(content)
        : content as List<int>;
    final method = number.isOdd ? 8 : 0;
    number++;
    final data = method == 8 ? ZLibEncoder(raw: true).convert(plain) : plain;
    final title = utf8.encode(name);
    final common = [
      (20, 2), (0, 2), (method, 2), (0, 4), (0, 4), //
      (data.length, 4), (plain.length, 4), (title.length, 2), (0, 2),
    ];
    list
      ..add(numbers([(0x02014b50, 4), (20, 2), ...common]))
      ..add(numbers([(0, 2), (0, 2), (0, 2), (0, 4), (out.length, 4)]))
      ..add(title);
    out
      ..add(numbers([(0x04034b50, 4), ...common]))
      ..add(title)
      ..add(data);
  });
  final start = out.length, size = list.length;
  return (out
        ..add(list.takeBytes())
        ..add(
          numbers([
            (0x06054b50, 4), (0, 4), (files.length, 2), (files.length, 2), //
            (size, 4), (start, 4), (0, 2),
          ]),
        ))
      .takeBytes();
}

/// The smallest picture, which says it is 3 by 2.
final _png = Uint8List(40)
  ..setAll(0, [0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10, 0, 0, 0, 13])
  ..setAll(16, [0, 0, 0, 3, 0, 0, 0, 2]);

Future<Book> _open(String name, Object content) async {
  final file = File('${_dir.path}/$name');
  content is String
      ? file.writeAsStringSync(content)
      : file.writeAsBytesSync(content as List<int>);
  return openBook(file.path);
}

Uint8List _palm(String type, List<List<int>> records) {
  final head = Uint8List(78 + records.length * 8);
  final data = ByteData.sublistView(head);
  head.setAll(60, latin1.encode(type));
  data.setUint16(76, records.length);
  var at = head.length;
  for (final (index, record) in records.indexed) {
    data.setUint32(78 + index * 8, at);
    at += record.length;
  }
  return Uint8List.fromList([...head, for (final record in records) ...record]);
}

void main() {
  setUp(() => _dir = Directory.systemTemp.createTempSync('readora-book-'));
  tearDown(() => _dir.deleteSync(recursive: true));

  const container =
      '<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>';
  Map<String, Object> epub() => {
    'mimetype': 'application/epub+zip',
    'META-INF/container.xml': container,
    'OPS/book.opf': '''
<package xmlns:dc="x"><metadata><dc:title>A &amp; B</dc:title><dc:creator>Ann</dc:creator></metadata>
<manifest><item id="n" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>
<item id="a" href="text/a%20one.xhtml" media-type="application/xhtml+xml"/>
<item id="b" href="text/b.xhtml" media-type="application/xhtml+xml"/>
<item id="p" href="p.png" properties="cover-image" media-type="image/png"/></manifest>
<spine><itemref idref="a"/><itemref idref="b"/></spine></package>''',
    'OPS/nav.xhtml': '<nav epub:type="toc"><ol><li><a href="text/a%20one.xhtml">One</a><ol><li><a href="text/b.xhtml#x">In <i>two</i></a></li></ol></li></ol></nav>',
    'OPS/text/a one.xhtml': '<html><head><title>no</title><style>p{}</style></head><body><h1>One</h1><p>He said <b>go</b>\n now<a href="b.xhtml#x">1</a>.</p><img src="../p.png"/></body></html>',
    'OPS/text/b.xhtml': '<body><p>First</p><p id="x">আমার সোনার বাংলা</p><ul><li>a<li>b</ul></body>',
    'OPS/p.png': _png,
  };

  test('EPUB: text, looks, links, pictures and contents', () async {
    final book = await _open('a.epub', zip(epub()));
    expect((book.title, book.author), ('A & B', 'Ann'));
    expect(
      [for (final block in book.blocks) block.text],
      [
        'One',
        'He said go now1.',
        '',
        'First',
        'আমার সোনার বাংলা',
        '• a',
        '• b',
      ],
    );
    expect(book.blocks.first.kind, BlockKind.heading);
    final runs = book.blocks[1].runs;
    expect((runs[0].start, runs[0].end, runs[0].style), (8, 10, RunStyle.bold));
    expect(book.anchors[runs[1].link], 4);
    expect(
      [
        for (final entry in book.contents)
          (entry.title, entry.level, entry.block),
      ],
      [('One', 0, 0), ('In two', 1, 4)],
    );
    final picture = book.blocks[2].picture!;
    expect((picture.width, picture.height), (3, 2));
    expect(await picture.load(), _png);
    expect(book.cover, picture);
    expect(book.chapterAt(3), 'One');
  });

  test('a protected EPUB is not opened', () async {
    final files = epub()
      ..['META-INF/encryption.xml'] =
          '<e:EncryptionMethod Algorithm="http://www.w3.org/2001/04/xmlenc#aes128-cbc"/>';
    await expectLater(
      _open('b.epub', zip(files)),
      throwsA(
        isA<BookProblem>().having((e) => e.message, 'message', contains('DRM')),
      ),
    );
  });

  test('FB2', () async {
    final book = await _open(
      'a.fb2',
      '''
<?xml version="1.0" encoding="utf-8"?><FictionBook xmlns:l="x"><description><title-info><author><first-name>Lev</first-name><last-name>T</last-name></author><book-title>War</book-title></title-info></description>
<body><section><title><p>Part</p><p>One</p></title><p>Text <emphasis>soft</emphasis><a l:href="#n1">[1]</a></p><image l:href="#p.png"/></section>
<section><title><p>Two</p></title><p>More</p></section></body>
<body name="notes"><section id="n1"><p>Note</p></section></body>
<binary id="p.png" content-type="image/png">${base64.encode(_png)}</binary></FictionBook>''',
    );
    expect((book.title, book.author), ('War', 'Lev T'));
    expect(
      [for (final block in book.blocks) block.text],
      ['Part\nOne', 'Text soft[1]', '', 'Two', 'More', 'Note'],
    );
    expect([for (final e in book.contents) e.title], ['Part One', 'Two']);
    expect(book.anchors[book.blocks[1].runs.last.link], 5);
    expect(book.cover, isNotNull);
  });

  test('comics are in the order of their numbers', () async {
    final book = await _open(
      'a.cbz',
      zip({
        'c/10.png': _png,
        'c/2.png': Uint8List.fromList([..._png, 1]),
        '__MACOSX/1.png': _png,
        'info.txt': 'x',
      }),
    );
    expect(book.comic, isTrue);
    expect(book.blocks, hasLength(2));
    expect((await book.blocks.first.picture!.load()).length, _png.length + 1);
    await expectLater(
      _open('b.cbr', 'Rar!${'x' * 100}'),
      throwsA(isA<BookProblem>()),
    );
  });

  test('Word, text, Markdown, web page and RTF', () async {
    final word = await _open(
      'a.docx',
      zip({
        'word/document.xml': '<w:document><w:body><w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Title</w:t></w:r></w:p><w:p><w:r><w:rPr><w:b/></w:rPr><w:t xml:space="preserve">Bold </w:t></w:r><w:r><w:t>text</w:t></w:r></w:p></w:body></w:document>',
      }),
    );
    expect(
      [for (final block in word.blocks) (block.kind, block.text)],
      [(BlockKind.heading, 'Title'), (BlockKind.text, 'Bold text')],
    );
    expect(word.blocks.last.runs.single.end, 5);

    final line = 'word ' * 12;
    final text = await _open(
      'a.txt',
      'Chapter 1\n\n${'$line\n' * 3}\n${'$line\n' * 3}\n',
    );
    expect(text.blocks, hasLength(3));
    expect(text.contents.single.title, 'Chapter 1');
    expect(text.blocks[1].text, isNot(contains('\n')));

    final mark = await _open(
      'a.md',
      '# Top\n\nSome **bold** and *soft* [link](#part-two) `x_y_z`\nsame\n\n- one\n- two\n\n```\na  b\n```\n\n## Part two\n> wise',
    );
    expect(
      [for (final block in mark.blocks) (block.kind, block.text)],
      [
        (BlockKind.heading, 'Top'),
        (BlockKind.text, 'Some bold and soft link x_y_z same'),
        (BlockKind.item, '• one'),
        (BlockKind.item, '• two'),
        (BlockKind.code, 'a  b'),
        (BlockKind.heading, 'Part two'),
        (BlockKind.quote, 'wise'),
      ],
    );
    expect(mark.anchors['#part-two'], 5);

    final web = await _open(
      'a.html',
      '<title>T</title><p>a &lt; b &eacute;<br>c<script>x<y</script><p>3 < 4',
    );
    expect(web.title, 'T');
    expect([for (final b in web.blocks) b.text], ['a < b é\nc', '3 < 4']);

    final rich = await _open(
      'a.rtf',
      r"{\rtf1\ansi{\fonttbl{\f0 Arial;}}Caf\'e9 {\b bold} \u2453?x\par Next\par}",
    );
    expect([for (final b in rich.blocks) b.text], ['Café bold কx', 'Next']);
  });

  test('MOBI with packed text, a link and a picture', () async {
    const body =
        '<html><body><h2>One</h2><p>go <a filepos=0000000098>on</a></p><img recindex="00001"/><h2>Two</h2><p>end</p></body></html>';
    final target = body.indexOf('<h2>Two');
    final text = latin1.encode(
      body.replaceFirst('0000000098', '$target'.padLeft(10, '0')),
    );
    // Only bytes that mean themselves, and one that repeats.
    final head = Uint8List(260);
    ByteData.sublistView(head)
      ..setUint16(0, 2)
      ..setUint16(8, 1)
      ..setUint32(20, 232)
      ..setUint32(28, 65001)
      ..setUint32(36, 6)
      ..setUint32(84, 250)
      ..setUint32(88, 4)
      ..setUint32(108, 2);
    head
      ..setAll(16, latin1.encode('MOBI'))
      ..setAll(250, latin1.encode('Name'));
    final book = await _open(
      'a.mobi',
      _palm('BOOKMOBI', [
        head,
        text,
        _png,
        [0],
      ]),
    );
    expect(book.title, 'Name');
    expect(
      [for (final block in book.blocks) block.text],
      ['One', 'go on', '', 'Two', 'end'],
    );
    expect(book.anchors[book.blocks[1].runs.single.link], 3);
    expect(book.contents, hasLength(2));

    ByteData.sublistView(head).setUint16(12, 2);
    await expectLater(
      _open(
        'b.mobi',
        _palm('BOOKMOBI', [
          head,
          text,
          [0],
        ]),
      ),
      throwsA(
        isA<BookProblem>().having((e) => e.message, 'message', contains('DRM')),
      ),
    );
  });

  test('a broken book says so', () async {
    await expectLater(
      _open('a.epub', 'PK${'x' * 200}'),
      throwsA(isA<BookProblem>()),
    );
    await expectLater(_open('a.txt', '  '), throwsA(isA<BookProblem>()));
  });
}
