import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:readora/book/book.dart';
import 'package:readora/book/book_formats.dart';
import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/bookmarks/outline_change.dart';
import 'package:readora/bookmarks/pdf_append.dart';
import 'package:readora/core/fold_text.dart';

import 'plain_pdf.dart';

/// Keeps Readora fast. The limits are far above what a common computer needs, so that only a
/// real slowdown fails. The times are printed, to compare versions.
void main() {
  late Directory dir;
  String at(String name) => '${dir.path}${Platform.pathSeparator}$name';
  setUp(() => dir = Directory.systemTemp.createTempSync('readora-speed-'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<T> within<T>(String name, int limit, Future<T> Function() run) async {
    final watch = Stopwatch()..start();
    final result = await run();
    printOnFailure('$name: ${watch.elapsedMilliseconds} ms');
    // ignore: avoid_print
    print('SPEED $name: ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsedMilliseconds, lessThan(limit), reason: name);
    return result;
  }

  test('a bookmark in a PDF of 200 MB', () async {
    final path = plainPdf(at('big.pdf'), 3000, bookmarks: false);
    // Much that isn't used, as with pictures. It comes before the end, like a new version.
    final text = File(path).readAsStringSync();
    final tail = text.substring(text.lastIndexOf('startxref'));
    final file = File(path).openSync(mode: FileMode.append);
    final random = math.Random(1);
    final block = Uint8List.fromList([
      0x25,
      for (var i = 0; i < (1 << 20) - 2; i++) 65 + random.nextInt(26),
      0x0A,
    ]);
    for (var i = 0; i < 200; i++) {
      file.writeFromSync(block);
    }
    file
      ..writeStringSync(tail)
      ..closeSync();
    final print = await within('fingerprint', 5000, () => fingerprint(path));
    final size = File(path).lengthSync();
    await within(
      'save a bookmark',
      5000,
      () => appendToPdf(path, print, const [
        OutlineChange([OutlineAddStep([], 'New', 2999)]),
      ]),
    );
    expect(File(path).lengthSync() - size, lessThan(64 * 1024));
  });

  test('a long book', () async {
    final file = File(at('long.txt'));
    final line = 'These are some words of a long book that has no end. ' * 4;
    file.writeAsStringSync(
      [for (var i = 0; i < 40000; i++) i % 400 == 0 ? 'Chapter $i' : '$line$i']
          .join('\n'),
    );
    final book = await within<Book>(
      'open a book of 9 MB',
      6000,
      () => openBook(file.path),
    );
    expect(book.contents, hasLength(100));
    await within('search in it', 4000, () async {
      final pattern = SearchPattern(
        'end. 39999',
        wholeWords: false,
        plain: false,
      );
      var found = 0;
      for (final block in book.blocks) {
        found += pattern.allMatches(block.text).length;
      }
      expect(found, 1);
    });
  });
}
