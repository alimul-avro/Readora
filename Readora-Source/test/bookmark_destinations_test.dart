import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_document/pdf_document.dart';
import 'package:readora/bookmarks/bookmark_destinations.dart';
import 'package:readora/storage/reader_database.dart';

void main() {
  group('BookmarkDestinationMath (page-index correctness)', () {
    test(
      'validates and converts first, second, middle, last, and single pages',
      () {
        expect(BookmarkDestinationMath.toPdfZeroBasedPageIndex(1, 1), 0);
        expect(BookmarkDestinationMath.fromPdfZeroBasedPageIndex(0, 1), 1);

        expect(BookmarkDestinationMath.toPdfZeroBasedPageIndex(1, 200), 0);
        expect(BookmarkDestinationMath.toPdfZeroBasedPageIndex(2, 200), 1);
        expect(BookmarkDestinationMath.toPdfZeroBasedPageIndex(100, 200), 99);
        expect(BookmarkDestinationMath.toPdfZeroBasedPageIndex(200, 200), 199);

        expect(
          BookmarkDestinationMath.fromPdfZeroBasedPageIndex(199, 200),
          200,
        );
      },
    );

    test('rejects invalid destinations instead of jumping to page 1', () {
      expect(
        () => BookmarkDestinationMath.toPdfZeroBasedPageIndex(0, 10),
        throwsRangeError,
      );
      expect(
        () => BookmarkDestinationMath.toPdfZeroBasedPageIndex(-3, 10),
        throwsRangeError,
      );
      expect(
        () => BookmarkDestinationMath.toPdfZeroBasedPageIndex(11, 10),
        throwsRangeError,
      );
      expect(
        BookmarkDestinationMath.resolveEffectivePage(
          overridePage: null,
          pdfDestPage: 0,
          pageCount: 10,
        ),
        isNull,
      );
      expect(
        BookmarkDestinationMath.resolveEffectivePage(
          overridePage: 7,
          pdfDestPage: 1,
          pageCount: 10,
        ),
        7,
      );
      // Out-of-range override safely falls back to valid PDF destination.
      expect(
        BookmarkDestinationMath.resolveEffectivePage(
          overridePage: 99,
          pdfDestPage: 4,
          pageCount: 10,
        ),
        4,
      );
    });
  });

  group('Batch destination embed & isolate safety', () {
    test(
      'embeds root and nested destinations while preserving outline tree',
      () async {
        final fixture = File('test/fixtures/sample.pdf').existsSync()
            ? File('test/fixtures/sample.pdf')
            : File('../../test/fixtures/sample.pdf');
        final original = fixture.readAsBytesSync();
        final originalCopy = Uint8List.fromList(original);

        final updated = await embedDestinationOverridesInIsolate(
          BatchDestinationEmbedRequest(
            bytes: original,
            edits: const [
              (path: [0], pageIndex: 1),
              (path: [0, 0], pageIndex: 0),
            ],
          ),
        );

        expect(original, equals(originalCopy));
        final reopened = PdfDocument.open(updated);
        final items = PdfOutline.of(reopened).items;
        expect(items, hasLength(1));
        expect(items.first.title, 'Existing Chapter');
        expect(items.first.destination?.pageIndex, 1);
        expect(items.first.children, hasLength(1));
        expect(items.first.children.first.title, 'Existing Section');
        expect(items.first.children.first.destination?.pageIndex, 0);
      },
    );
  });

  group('SQLite bookmark destination override persistence', () {
    test(
      'persists across reopen, updates, relinks, and clears cleanly',
      () async {
        final root = await Directory('.dart_tool/readora-tests')
            .create(recursive: true);
        final folder = await root.createTemp('bookmark-overrides-');
        final file = File(
          '${folder.path}${Platform.pathSeparator}readora.sqlite',
        );
        try {
          const docId = 'file:///sample.pdf';
          var db = ReaderDatabase(NativeDatabase(file));
          await db.ensureDocument(docId, 'sample.pdf');
          await db.upsertBookmarkOverride(
            documentId: docId,
            bookmarkId: 'Chapter 1',
            page: 14,
            path: '0',
            title: 'Chapter 1',
          );
          await db.upsertBookmarkOverride(
            documentId: docId,
            bookmarkId: 'Chapter 1/Section 1.2',
            page: 28,
            path: '0.1',
            title: 'Section 1.2',
          );
          // Update existing override
          await db.upsertBookmarkOverride(
            documentId: docId,
            bookmarkId: 'Chapter 1',
            page: 19,
            path: '0',
            title: 'Chapter 1',
          );
          await db.close();

          // Simulate app restart
          db = ReaderDatabase(NativeDatabase(file));
          final loaded = await db.loadBookmarkOverrides(docId);
          expect(loaded['Chapter 1']?.page, 19);
          expect(loaded['Chapter 1/Section 1.2']?.page, 28);

          // Relink preserves bookmark overrides
          const movedId = 'content://com.android.provider/doc/sample_moved.pdf';
          await db.relinkDocument(docId, movedId, 'sample.pdf');
          final afterRelink = await db.loadBookmarkOverrides(movedId);
          expect(afterRelink['Chapter 1']?.page, 19);
          expect(afterRelink['Chapter 1/Section 1.2']?.page, 28);

          // Clear after explicit PDF embed
          await db.clearBookmarkOverrides(movedId);
          expect(await db.loadBookmarkOverrides(movedId), isEmpty);
          await db.close();
        } finally {
          await folder.delete(recursive: true);
        }
      },
    );
  });
}
