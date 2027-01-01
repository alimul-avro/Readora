import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/bookmarks/outline_change.dart';
import 'package:readora/bookmarks/pdf_append.dart';
import 'package:readora/bookmarks/pdf_password.dart';
import 'package:readora/markup/text_marks.dart';

import 'plain_pdf.dart';

/// A PDF as many programs write it now: the objects are packed in streams, and so is the list
/// that tells where they are.
Uint8List packedPdf(int pages) {
  final inside = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Count $pages /Kids [${[for (var i = 0; i < pages; i++) '${3 + i} 0 R'].join(' ')}] >>',
    for (var i = 0; i < pages; i++) '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << >> >>',
  ];
  final heads = StringBuffer(), bodies = StringBuffer();
  for (final (index, object) in inside.indexed) {
    heads.write('${index + 1} ${bodies.length} ');
    bodies.write('$object ');
  }
  final plain = latin1.encode('$heads$bodies');
  final packed = zlib.encode(plain);
  final number = inside.length + 1;
  final out = BytesBuilder()..add(latin1.encode('%PDF-1.7\n%âãÏÓ\n'));
  final store = out.length;
  out
    ..add(
      latin1.encode(
        '$number 0 obj\n<< /Type /ObjStm /N ${inside.length} /First ${heads.length} /Filter /FlateDecode /Length ${packed.length} >>\nstream\n',
      ),
    )
    ..add(packed)
    ..add(latin1.encode('\nendstream\nendobj\n'));
  final start = out.length;
  List<int> row(int kind, int value, int index) => [
    kind,
    value >> 16 & 0xFF,
    value >> 8 & 0xFF,
    value & 0xFF,
    index,
  ];
  final list = zlib.encode([
    ...row(0, 0, 0),
    for (var i = 0; i < inside.length; i++) ...row(2, number, i),
    ...row(1, store, 0),
    ...row(1, start, 0),
  ]);
  out
    ..add(
      latin1.encode(
        '${number + 1} 0 obj\n<< /Type /XRef /Size ${number + 2} /Root 1 0 R /W [1 3 1] /Filter /FlateDecode /Length ${list.length} >>\nstream\n',
      ),
    )
    ..add(list)
    ..add(latin1.encode('\nendstream\nendobj\nstartxref\n$start\n%%EOF'));
  return out.takeBytes();
}

void main() {
  late Directory dir;
  String at(String name) => '${dir.path}${Platform.pathSeparator}$name';
  setUp(() => dir = Directory.systemTemp.createTempSync('readora-kinds-'));
  tearDown(() => dir.deleteSync(recursive: true));

  Uint8List plain(int pages) =>
      File(plainPdf(at('plain.pdf'), pages, bookmarks: false))
          .readAsBytesSync();

  /// Saves bookmarks and marks twice, and looks at everything that was there before.
  Future<void> check(Uint8List bytes, {String? password}) async {
    final path = at('kind.pdf');
    File(path).writeAsBytesSync(bytes);
    PdfDocument open() => PdfDocument.open(
      File(path).readAsBytesSync(),
      password: password ?? '',
    );
    final pages = open().pageCount;
    final before = PdfOutline.of(open()).items.length;
    var digest = await fingerprint(path);
    for (var round = 1; round <= 2; round++) {
      digest = await appendToPdf(path, digest, [
        OutlineChange([OutlineAddStep(const [], 'বুকমার্ক $round', pages - 1)]),
        MarksChange(
          add: [
            TextMark(
              page: pages,
              kind: MarkKind.highlight,
              rects: const [(50, 100, 150, 112)],
              text: '',
              name: TextMark.newName(),
            ),
          ],
        ),
      ], password: password ?? '');
      final saved = File(path).readAsBytesSync();
      expect(saved.sublist(0, bytes.length), bytes, reason: 'only added to');
      final document = open();
      expect(document.pageCount, pages);
      final items = PdfOutline.of(document).items;
      expect(items, hasLength(before + round));
      expect(items.last.title, 'বুকমার্ক $round');
      expect(items.last.destination?.pageIndex, pages - 1);
      expect(document.page(pages - 1).annotations, hasLength(round));
    }
  }

  test('a plain PDF, also one of a single page', () async {
    await check(plain(5));
    await check(plain(1));
  });
  test('objects in packed streams', () => check(packedPdf(4)));
  test('no line end after the last line', () async {
    final bytes = plain(2);
    await check(Uint8List.sublistView(bytes, 0, bytes.length - 1));
  });
  test('empty lines after the end', () async {
    await check(Uint8List.fromList([...plain(2), 13, 10, 13, 10, 0, 0]));
  });
  test('bookmarks that another program saved', () async {
    final editor = PdfEditor(PdfDocument.open(packedPdf(3)))
      ..addOutlineItem('Old', pageIndex: 1);
    await check(editor.save());
  });
  test('a password', () async {
    File(at('open.pdf')).writeAsBytesSync(packedPdf(3));
    await changePassword(at('open.pdf'), at('locked.pdf'), password: 'one');
    await check(File(at('locked.pdf')).readAsBytesSync(), password: 'one');
  });
  test('a broken PDF is refused and stays as it is', () async {
    for (final bytes in [
      Uint8List.fromList(latin1.encode('%PDF-1.7\nnothing\n')),
      Uint8List(0),
    ]) {
      final path = at('bad.pdf');
      File(path).writeAsBytesSync(bytes);
      await expectLater(
        appendToPdf(path, await fingerprint(path), const [
          OutlineChange([OutlineAddStep([], 'x', 0)]),
        ]),
        throwsA(anything),
      );
      expect(File(path).readAsBytesSync(), bytes);
    }
  });
}
