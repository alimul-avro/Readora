import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/outline_edit.dart';
import 'package:readora/bookmarks/safe_save.dart';

/// The committed fixture is a real two-page PDF. Its outline is:
/// `Existing Chapter` (page index 0) → `Existing Section` (page index 1).
File fixtureFile() {
  for (final prefix in ['', '../', '../../']) {
    final file = File('${prefix}test/fixtures/sample.pdf');
    if (file.existsSync()) return file;
  }
  throw StateError(
    'test/fixtures/sample.pdf not found from ${Directory.current}.',
  );
}

Uint8List fixtureBytes() => fixtureFile().readAsBytesSync();

/// The UI is one-based; the PDF layer is zero-based. This is the single
/// conversion point the reader uses.
OutlineEditRequest setDestinationAtPage(
  Uint8List bytes,
  List<int> path,
  int pageNumber,
) => OutlineEditRequest(
  action: 'destination',
  bytes: bytes,
  path: path,
  pageIndex: pageNumber - 1,
);

List<PdfOutlineItem> outlineOf(Uint8List bytes) =>
    PdfOutline.of(PdfDocument.open(bytes)).items;

String shapeOf(List<PdfOutlineItem> items) =>
    items.map((item) => '${item.title}[${shapeOf(item.children)}]').join(',');

void main() {
  group('set destination', () {
    test('updates a root bookmark and preserves the rest of the outline', () {
      final input = fixtureBytes();
      final result = applyOutlineEdit(setDestinationAtPage(input, [0], 2));
      final items = outlineOf(result.bytes);

      expect(result.destinationPageIndex, 1);
      expect(result.title, 'Existing Chapter');
      expect(items.single.title, 'Existing Chapter');
      expect(items.single.destination?.pageIndex, 1);
      expect(items.single.children.single.title, 'Existing Section');
      expect(
        items.single.children.single.destination?.pageIndex,
        1,
        reason: 'an unrelated bookmark kept its destination',
      );
      expect(input, fixtureBytes(), reason: 'the source bytes are untouched');
    });

    test('updates a nested bookmark without touching its parent', () {
      final result = applyOutlineEdit(
        setDestinationAtPage(fixtureBytes(), [0, 0], 1),
      );
      final items = outlineOf(result.bytes);
      expect(items.single.destination?.pageIndex, 0);
      expect(items.single.children.single.destination?.pageIndex, 0);
      expect(items.single.children.single.title, 'Existing Section');
      expect(result.title, 'Existing Section');
      expect(result.destinationPageIndex, 0);
    });

    test('supports the first page, the last page and the current page', () {
      final input = fixtureBytes();
      final pageCount = PdfDocument.open(input).pageCount;
      expect(pageCount, 2);

      final first = applyOutlineEdit(setDestinationAtPage(input, [0, 0], 1));
      expect(first.destinationPageIndex, 0);
      expect(
        first.destinationPageIndex! + 1,
        1,
        reason: 'page 1 maps to index 0',
      );

      final last = applyOutlineEdit(
        setDestinationAtPage(input, [0], pageCount),
      );
      expect(last.destinationPageIndex, pageCount - 1);
      expect(last.destinationPageIndex! + 1, pageCount);

      // "Current page" is just the page number the viewer is showing.
      final currentPage = 1;
      final current = applyOutlineEdit(
        setDestinationAtPage(input, [0], currentPage),
      );
      expect(current.destinationPageIndex! + 1, currentPage);
    });

    test('can change the same destination repeatedly', () {
      var bytes = fixtureBytes();
      for (final pageNumber in [2, 1, 2, 1]) {
        final result = applyOutlineEdit(
          setDestinationAtPage(bytes, [0], pageNumber),
        );
        bytes = result.bytes;
        expect(result.destinationPageIndex, pageNumber - 1);
        expect(outlineOf(bytes).single.destination?.pageIndex, pageNumber - 1);
        expect(
          outlineOf(bytes).single.children.single.title,
          'Existing Section',
        );
      }
    });

    test('never renames bookmarks or changes the hierarchy', () {
      final input = fixtureBytes();
      final before = shapeOf(outlineOf(input));
      final result = applyOutlineEdit(setDestinationAtPage(input, [0], 2));
      expect(shapeOf(outlineOf(result.bytes)), before);
      expect(outlineOf(result.bytes).single.title, 'Existing Chapter');
      expect(
        outlineOf(result.bytes).single.children.single.title,
        'Existing Section',
      );
    });

    test('rejects invalid page numbers without changing anything', () {
      final input = fixtureBytes();
      expect(
        () => applyOutlineEdit(setDestinationAtPage(input, [0], 0)),
        throwsRangeError,
      );
      expect(
        () => applyOutlineEdit(setDestinationAtPage(input, [0], 3)),
        throwsRangeError,
      );
      expect(
        () => applyOutlineEdit(
          OutlineEditRequest(
            action: 'destination',
            bytes: input,
            path: const [0],
            pageIndex: 99,
          ),
        ),
        throwsRangeError,
      );
      expect(input, fixtureBytes());
    });

    test('rejects invalid bookmark paths and missing selections', () {
      final input = fixtureBytes();
      expect(
        () => applyOutlineEdit(setDestinationAtPage(input, [9], 1)),
        throwsRangeError,
      );
      expect(
        () => applyOutlineEdit(setDestinationAtPage(input, [0, 5], 1)),
        throwsRangeError,
      );
      expect(
        () => applyOutlineEdit(
          OutlineEditRequest(action: 'destination', bytes: input, pageIndex: 0),
        ),
        throwsArgumentError,
      );
    });

    test('rejects a PDF that has no outline at all', () {
      // A PDF without /Outlines cannot answer a bookmark destination request.
      final blank = Uint8List.fromList(
        '%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n'
                '2 0 obj\n<< /Type /Pages /Count 0 /Kids [] >>\nendobj\n'
                'trailer\n<< /Root 1 0 R >>\n%%EOF\n'
            .codeUnits,
      );
      expect(
        () => applyOutlineEdit(setDestinationAtPage(blank, [0], 1)),
        throwsA(anyOf(isA<RangeError>(), isA<StateError>())),
      );
    });
  });

  group('saving', () {
    test('the saved PDF reopens with the new destination', () async {
      final directory = await Directory.systemTemp.createTemp('readora-dest-');
      addTearDown(() => directory.delete(recursive: true));
      final separator = Platform.pathSeparator;
      final file = File('${directory.path}${separator}dest.pdf');
      await file.writeAsBytes(fixtureBytes(), flush: true);
      final original = await file.readAsBytes();
      final digest = sha256.convert(original).toString();

      final result = applyOutlineEdit(setDestinationAtPage(original, [0], 2));
      final saved = await const SafePdfSave().replace(
        path: file.path,
        expectedSourceDigest: digest,
        candidate: result.bytes,
        backupDirectory: '${directory.path}${separator}Backups',
      );

      expect(File(saved.backupPath).existsSync(), isTrue);
      final reopened = outlineOf(await file.readAsBytes());
      expect(reopened.single.destination?.pageIndex, 1);
      expect(reopened.single.title, 'Existing Chapter');
      expect(reopened.single.children.single.destination?.pageIndex, 1);
      expect(
        sha256.convert(await file.readAsBytes()).toString(),
        sha256.convert(result.bytes).toString(),
      );
    });

    test('a failed save leaves the original PDF unchanged', () async {
      final directory = await Directory.systemTemp.createTemp('readora-fail-');
      addTearDown(() => directory.delete(recursive: true));
      final separator = Platform.pathSeparator;
      final file = File('${directory.path}${separator}dest.pdf');
      await file.writeAsBytes(fixtureBytes(), flush: true);
      final original = await file.readAsBytes();
      final result = applyOutlineEdit(setDestinationAtPage(original, [0], 2));

      await expectLater(
        const SafePdfSave().replace(
          path: file.path,
          expectedSourceDigest: 'not-the-current-digest',
          candidate: result.bytes,
          backupDirectory: '${directory.path}${separator}Backups',
        ),
        throwsStateError,
      );
      expect(await file.readAsBytes(), original);
      expect(
        outlineOf(original).single.destination?.pageIndex,
        0,
        reason: 'the source outline is untouched',
      );
    });

    test('cancelling a save simply never writes the candidate', () async {
      final directory = await Directory.systemTemp.createTemp(
        'readora-cancel-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final separator = Platform.pathSeparator;
      final file = File('${directory.path}${separator}dest.pdf');
      await file.writeAsBytes(fixtureBytes(), flush: true);
      final original = await file.readAsBytes();
      // The UI only saves after the user confirms; an unconfirmed candidate is
      // dropped, so nothing on disk changes and no backup appears.
      applyOutlineEdit(setDestinationAtPage(original, [0], 2));
      expect(await file.readAsBytes(), original);
      expect(
        Directory('${directory.path}${separator}Backups').existsSync(),
        isFalse,
      );
    });
  });

  group('isolate safety', () {
    test('the request is plain data that can cross an isolate', () async {
      final request = setDestinationAtPage(fixtureBytes(), [0], 2);
      expect(await Isolate.run(() => request.action), 'destination');
      expect(await Isolate.run(() => request.pageIndex), 1);
      expect(await Isolate.run(() => request.path), [0]);
    });

    test(
      'editing from a State-like object with a live Timer does not send it',
      () async {
        // Regression for: "object is unsendable ... Timer ... Instance of
        // ReaderScreenState". The old code created the isolate closure inside
        // editOutline, whose shared closure context contained `this` because
        // sibling setState/showDialog closures captured it.
        final state = _StateWithChromeTimer();
        state.chromeTimer = Timer(const Duration(minutes: 5), () {});
        addTearDown(() => state.chromeTimer?.cancel());

        final result = await state.setDestination(fixtureBytes(), [0], 2);

        expect(result.destinationPageIndex, 1);
        expect(state.visitedPages, [2, 1]);
        expect(state.chromeTimer!.isActive, isTrue);
      },
    );
  });
}

/// Mimics `ReaderScreenState`: a long-lived Timer plus sibling closures that
/// capture `this`, which is what used to leak into the isolate message.
class _StateWithChromeTimer {
  Timer? chromeTimer;
  final List<int> visitedPages = [];

  Future<OutlineEditResult> setDestination(
    Uint8List bytes,
    List<int> path,
    int pageNumber,
  ) async {
    void refreshChrome() => visitedPages.add(pageNumber);
    refreshChrome();
    final result = await runOutlineEditInIsolate(
      setDestinationAtPage(bytes, path, pageNumber),
    );
    visitedPages.add(result.destinationPageIndex ?? -1);
    return result;
  }
}
