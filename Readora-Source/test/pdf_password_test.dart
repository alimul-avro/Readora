import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/bookmarks/outline_change.dart';
import 'package:readora/bookmarks/pdf_append.dart';
import 'package:readora/bookmarks/pdf_password.dart';

void main() {
  late Directory dir;
  late String source, locked, open;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('readora-password-');
    String at(String name) => '${dir.path}${Platform.pathSeparator}$name';
    source = at('a.pdf');
    locked = at('b.pdf');
    open = at('c.pdf');
    File(source)
        .writeAsBytesSync(File('test/fixtures/sample.pdf').readAsBytesSync());
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Uint8List bytes(String path) => File(path).readAsBytesSync();

  test('a PDF opens only with the password that was set', () async {
    await changePassword(source, locked, password: 'pä55 ওয়ার্ড');
    final saved = bytes(locked);
    expect(() => PdfDocument.open(saved), throwsA(isA<CosPasswordException>()));
    expect(
      () => PdfDocument.open(saved, password: 'other'),
      throwsA(isA<CosPasswordException>()),
    );
    final document = PdfDocument.open(saved, password: 'pä55 ওয়ার্ড');
    expect(document.pageCount, 2);
    expect(PdfOutline.of(document).items.single.title, 'Existing Chapter');
    final text = latin1.decode(saved);
    expect(text, isNot(contains('Existing Chapter')));
    expect(text, contains('/AESV3'));
  });

  test('bookmarks can be saved in a PDF with a password', () async {
    await changePassword(source, locked, password: 'one');
    const change = [
      OutlineChange([OutlineAddStep([], 'Secret', 1)]),
    ];
    final print = await fingerprint(locked);
    await expectLater(
      appendToPdf(locked, print, change),
      throwsUnsupportedError,
    );
    await appendToPdf(locked, print, change, password: 'one');
    expect(
      PdfOutline.of(PdfDocument.open(bytes(locked), password: 'one'))
          .items
          .last
          .title,
      'Secret',
    );
    expect(latin1.decode(bytes(locked)), isNot(contains('Secret')));

    // Another password, and then none.
    await changePassword(locked, open, oldPassword: 'one', password: 'two');
    expect(
      () => PdfDocument.open(bytes(open), password: 'one'),
      throwsA(isA<CosPasswordException>()),
    );
    await changePassword(open, locked, oldPassword: 'two');
    final plain = PdfDocument.open(bytes(locked));
    expect(plain.cos.isEncrypted, isFalse);
    expect(PdfOutline.of(plain).items.last.title, 'Secret');
  });

  test('a wrong old password changes nothing', () async {
    await changePassword(source, locked, password: 'one');
    final before = bytes(locked);
    await expectLater(
      changePassword(locked, open, oldPassword: 'x', password: 'two'),
      throwsUnsupportedError,
    );
    expect(File(open).existsSync(), isFalse);
    expect(bytes(locked), before);
  });
}
