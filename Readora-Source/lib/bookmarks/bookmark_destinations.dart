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
