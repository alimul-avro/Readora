import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/bookmarks/mapped_file.dart';
import 'package:readora/bookmarks/outline_change.dart';
import 'package:readora/bookmarks/pdf_append.dart';

/// A real PDF of two pages: `Existing Chapter` (page 1) with `Existing Section` (page 2).
Uint8List fixture() => File('test/fixtures/sample.pdf').readAsBytesSync();

List<PdfOutlineItem> outlineOf(Uint8List bytes) =>
    PdfOutline.of(PdfDocument.open(bytes)).items;

String shapeOf(List<PdfOutlineItem> items) =>
    items.map((item) => '${item.title}[${shapeOf(item.children)}]').join(',');

const add = OutlineChange([OutlineAddStep([], 'New', 1)]);

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('readora-append-');
    file = File('${dir.path}${Platform.pathSeparator}Bücher ১.pdf')
      ..writeAsBytesSync(fixture());
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a saved bookmark only adds to the end of the same file', () async {
    final before = fixture();
    final print = await fingerprint(file.path);
    final after = await appendToPdf(file.path, print, const [add]);

    final saved = file.readAsBytesSync();
    expect(saved.sublist(0, before.length), before);
    expect(saved.length - before.length, lessThan(8 * 1024));
    expect(
      shapeOf(outlineOf(saved)),
      'Existing Chapter[Existing Section[]],New[]',
    );
    expect(outlineOf(saved).last.destination?.pageIndex, 1);
    expect(dir.listSync(), hasLength(1), reason: 'no copy is made');
    expect(after, isNot(print));
    expect(await fingerprint(file.path), after);

    // And again, on top of it.
    await appendToPdf(file.path, after, const [
      OutlineChange([
        OutlineRenameStep([1], 'Renamed'),
      ]),
    ]);
    expect(
      shapeOf(outlineOf(file.readAsBytesSync())),
      'Existing Chapter[Existing Section[]],Renamed[]',
    );
  });

  test('saves while another program has the file open', () async {
    final reader = file.openSync();
    addTearDown(reader.closeSync);
    await appendToPdf(file.path, await fingerprint(file.path), const [add]);
    expect(outlineOf(file.readAsBytesSync()), hasLength(2));
  });

  test('add, rename, move, delete and destinations are saved together', () {
    final result = applyOutlineSteps(
      fixture(),
      const [
        OutlineAddStep([], 'A', 0),
        OutlineAddStep([1], 'A1', 1),
        OutlineRenameStep([1, 0], 'A one'),
        // The section goes below the new bookmark, then its old chapter goes away.
        OutlineMoveStep(
          sourcePath: [0, 0],
          targetParentPath: [1],
          targetIndex: 0,
        ),
        OutlineDeleteStep([0]),
        OutlineAddStep([], 'B', 0),
      ],
      [
        (path: const [0, 1], pageIndex: 0, top: null),
      ],
    );
    final items = outlineOf(result);
    expect(shapeOf(items), 'A[Existing Section[],A one[]],B[]');
    expect(items[0].children[0].destination?.pageIndex, 1);
    expect(items[0].children[1].destination?.pageIndex, 0);
  });

  test('can change the same destination again and again', () {
    var bytes = fixture();
    for (final page in [1, 0, 1, 0]) {
      bytes = applyOutlineSteps(bytes, const [], [
        (path: const [0], pageIndex: page, top: null),
      ]);
      expect(outlineOf(bytes).single.destination?.pageIndex, page);
      expect(outlineOf(bytes).single.children.single.destination?.pageIndex, 1);
    }
  });

  test('a changed file is refused and left alone', () async {
    final print = await fingerprint(file.path);
    file.writeAsStringSync('changed');
    await expectLater(
      appendToPdf(file.path, print, const [add]),
      throwsStateError,
    );
    expect(file.readAsStringSync(), 'changed');
  });

  test('a save that goes wrong is undone', () {
    expect(
      () => appendToPdfSync(
        file.path,
        fingerprintSync(file.path),
        const [add],
        onWritten: (path) {
          // The last written byte is damaged on its way to the disk.
          final raf = File(path).openSync(mode: FileMode.append);
          raf.setPositionSync(raf.lengthSync() - 1);
          raf.writeByteSync(0);
          raf.closeSync();
        },
      ),
      throwsStateError,
    );
    expect(file.readAsBytesSync(), fixture());
  });

  test('wrong pages, paths, titles and outlines change nothing', () async {
    final print = await fingerprint(file.path);
    for (final change in const [
      OutlineChange([OutlineAddStep([], 'A', 2)]),
      OutlineChange([OutlineAddStep([], 'A', -1)]),
      OutlineChange([OutlineAddStep([], '  ', 0)]),
      OutlineChange([
        OutlineDeleteStep([4]),
      ]),
      OutlineChange([
        OutlineRenameStep([0, 5], 'A'),
      ]),
      OutlineChange([
        OutlineMoveStep(
          sourcePath: [0],
          targetParentPath: [0, 0],
          targetIndex: 0,
        ),
      ]),
      OutlineChange([], [], [
        ['Something else', <Object?>[]],
      ]),
    ]) {
      await expectLater(
        appendToPdf(file.path, print, [change]),
        throwsA(isA<Error>()),
      );
    }
    expect(file.readAsBytesSync(), fixture());
    expect(await fingerprint(file.path), print);
  });

  test('says when a PDF cannot be edited', () async {
    const shape = [
      [
        'Existing Chapter',
        [
          ['Existing Section', <Object?>[]],
        ],
      ],
    ];
    await checkEditable(file.path, shape: shape);
    await expectLater(
      checkEditable(file.path, shape: const []),
      throwsStateError,
    );
  });

  test('works from a State with a live Timer', () async {
    // Nothing but the plain data may go to the worker.
    final state = _State();
    addTearDown(state.timer.cancel);
    await state.save(file.path);
    expect(state.saved, 1);
  });

  test('a mapped file has the bytes of the file', () {
    expect(withFileBytes(file.path, Uint8List.fromList), fixture());
    File('${dir.path}/empty').writeAsBytesSync([]);
    expect(withFileBytes('${dir.path}/empty', (bytes) => bytes.length), 0);
    expect(
      () => withFileBytes('${dir.path}/missing', (bytes) => bytes.length),
      throwsA(isA<FileSystemException>()),
    );
  });
}

class _State {
  final timer = Timer(const Duration(minutes: 5), () {});
  int saved = 0;

  Future<void> save(String path) async {
    void done() => saved++;
    await appendToPdf(path, await fingerprint(path), const [add]);
    done();
  }
}
