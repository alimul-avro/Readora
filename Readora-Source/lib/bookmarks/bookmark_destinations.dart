import 'dart:isolate';
import 'dart:typed_data';

import 'package:pdf_document/pdf_document.dart';

import 'bookmark_move_engine.dart';
import 'outline_writer.dart';

/// Represents a persisted or pending bookmark destination override.
///
/// Readora uses **one-based page numbers (`1..pageCount`)** throughout the UI
/// and SQLite layer, and converts to **zero-based page indices (`0..pageCount-1`)**
/// strictly at the PDF COS/outline boundary via [toPdfZeroBasedPageIndex].
class BookmarkDestinationOverride {
  const BookmarkDestinationOverride({
    required this.bookmarkId,
    required this.page,
    required this.path,
    required this.title,
  });

  /// Stable content-based bookmark identifier (ancestor titles + title +
  /// sibling occurrence), independent of destination page or sibling shifts.
  final String bookmarkId;

  /// One-based target PDF page number (`1..pageCount`).
  final int page;

  /// Zero-based outline path captured when the override was recorded.
  final List<int> path;

  /// Bookmark title at the time of assignment.
  final String title;
}

/// Plain-data batch request for embedding pending destination overrides into
/// candidate PDF bytes inside a worker isolate when the user explicitly saves.
class BatchDestinationEmbedRequest {
  const BatchDestinationEmbedRequest({
    required this.bytes,
    required this.edits,
  });

  final Uint8List bytes;

  /// Each entry carries a zero-based outline [path] and a zero-based
  /// [pageIndex].
  final List<({List<int> path, int pageIndex})> edits;
}

/// Top-level isolate worker entry point (captures only [request]).
Future<Uint8List> embedDestinationOverridesInIsolate(
  BatchDestinationEmbedRequest request,
) => Isolate.run(() => applyBatchDestinationEmbed(request));

/// Plain-data request for embedding both pending hierarchical bookmark moves
/// and pending destination overrides into candidate PDF bytes inside a worker
/// isolate.
class BatchOutlinePersistRequest {
  const BatchOutlinePersistRequest({
    required this.bytes,
    required this.moves,
    required this.destinationEdits,
  });

  final Uint8List bytes;
  final List<OutlineMoveStep> moves;

  /// Post-move zero-based `(path, pageIndex)` pairs for destination overrides.
  final List<({List<int> path, int pageIndex})> destinationEdits;
}

/// Top-level isolate worker entry point for [applyBatchOutlinePersist].
Future<Uint8List> persistOutlineChangesInIsolate(
  BatchOutlinePersistRequest request,
) => Isolate.run(() => applyBatchOutlinePersist(request));

/// Pure, isolate-safe function that applies all pending hierarchical moves
/// first (via [OutlineWriter.moveItemsBatch]) and then all post-move
/// destination overrides (via [applyBatchDestinationEmbed]).
Uint8List applyBatchOutlinePersist(BatchOutlinePersistRequest request) {
  if (request.bytes.isEmpty) {
    throw ArgumentError('The document contains no data.');
  }
  var current = request.bytes;
  if (request.moves.isNotEmpty) {
    current = const OutlineWriter().moveItemsBatch(current, request.moves);
  }
  if (request.destinationEdits.isNotEmpty) {
    current = applyBatchDestinationEmbed(
      BatchDestinationEmbedRequest(
        bytes: current,
        edits: request.destinationEdits,
      ),
    );
  }
  return current;
}

/// Pure function that applies all [request.edits] using [OutlineWriter],
/// verifies every updated destination by reopening the produced bytes, and
/// returns the candidate PDF without mutating the source bytes.
Uint8List applyBatchDestinationEmbed(BatchDestinationEmbedRequest request) {
  if (request.bytes.isEmpty) {
    throw ArgumentError('The document contains no data.');
  }
  if (request.edits.isEmpty) {
    return request.bytes;
  }
  const writer = OutlineWriter();
  var current = request.bytes;
  final initialDoc = PdfDocument.open(current);
  final pageCount = initialDoc.pageCount;

  for (final edit in request.edits) {
    if (edit.pageIndex < 0 || edit.pageIndex >= pageCount) {
      throw RangeError.range(
        edit.pageIndex,
        0,
        pageCount - 1,
        'pageIndex',
        'Destination page is outside this document.',
      );
    }
    current = writer.changeDestination(current, edit.path, edit.pageIndex);
  }

  final verified = PdfDocument.open(current);
  if (verified.pageCount != pageCount) {
    throw StateError('The page count changed while embedding destinations.');
  }
  final items = PdfOutline.of(verified).items;
  for (final edit in request.edits) {
    final target = _itemAt(items, edit.path);
    if (target.destination?.pageIndex != edit.pageIndex) {
      throw StateError('Embedded bookmark destination verification failed.');
    }
  }
  return current;
}

PdfOutlineItem _itemAt(List<PdfOutlineItem> root, List<int> path) {
  if (path.isEmpty) throw ArgumentError('A bookmark path is required.');
  var list = root;
  for (var i = 0; i < path.length - 1; i++) {
    final idx = path[i];
    if (idx < 0 || idx >= list.length) {
      throw RangeError('Invalid bookmark path.');
    }
    list = list[idx].children;
  }
  final last = path.last;
  if (last < 0 || last >= list.length) {
    throw RangeError('Invalid bookmark path.');
  }
  return list[last];
}

/// Boundary conversion and validation helpers for bookmark page destinations.
abstract final class BookmarkDestinationMath {
  /// Validates a one-based UI/DB page number against [pageCount].
  static int validateOneBasedPage(int page, int pageCount) {
    if (pageCount < 1) {
      throw StateError('The PDF has no pages.');
    }
    if (page < 1 || page > pageCount) {
      throw RangeError.range(
        page,
        1,
        pageCount,
        'page',
        'Page number must be between 1 and $pageCount.',
      );
    }
    return page;
  }

  /// Converts a validated one-based UI page (`1..pageCount`) to a zero-based
  /// PDF page index (`0..pageCount-1`).
  static int toPdfZeroBasedPageIndex(int oneBasedPage, int pageCount) =>
      validateOneBasedPage(oneBasedPage, pageCount) - 1;

  /// Converts a zero-based PDF page index (`0..pageCount-1`) to a one-based
  /// UI page (`1..pageCount`).
  static int fromPdfZeroBasedPageIndex(int zeroBasedPageIndex, int pageCount) {
    if (pageCount < 1) {
      throw StateError('The PDF has no pages.');
    }
    if (zeroBasedPageIndex < 0 || zeroBasedPageIndex >= pageCount) {
      throw RangeError.range(
        zeroBasedPageIndex,
        0,
        pageCount - 1,
        'zeroBasedPageIndex',
      );
    }
    return zeroBasedPageIndex + 1;
  }

  /// Resolves the effective one-based destination page for a bookmark, giving
  /// precedence to any valid persisted override while validating against
  /// [pageCount]. Returns `null` only if neither override nor embedded PDF
  /// destination is valid.
  static int? resolveEffectivePage({
    required int? overridePage,
    required int? pdfDestPage,
    required int pageCount,
  }) {
    if (pageCount < 1) return null;
    if (overridePage != null &&
        overridePage >= 1 &&
        overridePage <= pageCount) {
      return overridePage;
    }
    if (pdfDestPage != null && pdfDestPage >= 1 && pdfDestPage <= pageCount) {
      return pdfDestPage;
    }
    return null;
  }
}
