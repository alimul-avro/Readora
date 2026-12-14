import 'dart:ui' show Offset, Rect, Size;

/// Pure coordinate transformation utilities connecting:
/// 1. **PDF page coordinates** (top-left origin, in PDF points `[0..pageWidth] x [0..pageHeight]`)
/// 2. **Rendered page coordinates** (Flutter logical pixels inside `pageRect`)
/// 3. **PDF user-space coordinates** (bottom-left origin, used by `pdf_document` export)
/// 4. **Rotated viewport coordinates** for 0°, 90°, 180°, and 270° clockwise display rotation.
abstract final class MarkupCoordinates {
  /// Normalizes any quarter-turn count into `{0, 1, 2, 3}`.
  static int normalizeQuarterTurns(int quarterTurns) =>
      ((quarterTurns % 4) + 4) % 4;

  /// Converts a local pointer position inside a rendered page [pageSize]
  /// (`0..pageSize.width`, `0..pageSize.height`) to PDF page coordinates
  /// (`0..pdfWidth`, `0..pdfHeight`).
  static Offset renderedLocalToPdf({
    required Offset localPosition,
    required Size renderedPageSize,
    required double pdfWidth,
    required double pdfHeight,
  }) {
    if (renderedPageSize.width <= 0 ||
        renderedPageSize.height <= 0 ||
        pdfWidth <= 0 ||
        pdfHeight <= 0) {
      return Offset.zero;
    }
    final x = (localPosition.dx / renderedPageSize.width * pdfWidth).clamp(
      0.0,
      pdfWidth,
    );
    final y = (localPosition.dy / renderedPageSize.height * pdfHeight).clamp(
      0.0,
      pdfHeight,
    );
    return Offset(x, y);
  }

  /// Converts a PDF page coordinate `(pdfX, pdfY)` (top-left origin) to a
  /// canvas [Offset] inside [pageRect].
  static Offset pdfToCanvas({
    required double pdfX,
    required double pdfY,
    required Rect pageRect,
    required double pdfWidth,
    required double pdfHeight,
  }) {
    if (pdfWidth <= 0 || pdfHeight <= 0) return pageRect.topLeft;
    final sx = pageRect.width / pdfWidth;
    final sy = pageRect.height / pdfHeight;
    return Offset(pageRect.left + pdfX * sx, pageRect.top + pdfY * sy);
  }

  /// Converts a top-left PDF page coordinate `(pdfX, pdfY)` to PDF user-space
  /// coordinates (bottom-left origin) for embedding standard PDF annotations.
  static ({double x, double y}) pdfTopLeftToUserSpace({
    required double pdfX,
    required double pdfY,
    required double pdfHeight,
  }) => (x: pdfX, y: pdfHeight - pdfY);

  /// Maps a point in an unrotated child box of [unrotatedSize] to its visual
  /// screen position after `RotatedBox(quarterTurns: quarterTurns)`.
  ///
  /// Matches Flutter's `RenderRotatedBox` clockwise 90° step convention.
  static Offset unrotatedToRotatedScreen({
    required Offset point,
    required Size unrotatedSize,
    required int quarterTurns,
  }) {
    final q = normalizeQuarterTurns(quarterTurns);
    return switch (q) {
      0 => point,
      1 => Offset(unrotatedSize.height - point.dy, point.dx),
      2 => Offset(
        unrotatedSize.width - point.dx,
        unrotatedSize.height - point.dy,
      ),
      3 => Offset(point.dy, unrotatedSize.width - point.dx),
      _ => point,
    };
  }

  /// Inverse of [unrotatedToRotatedScreen]: maps a screen pointer position in
  /// the rotated box back to the child's unrotated local coordinate space.
  static Offset rotatedScreenToUnrotated({
    required Offset screenPoint,
    required Size unrotatedSize,
    required int quarterTurns,
  }) {
    final q = normalizeQuarterTurns(quarterTurns);
    return switch (q) {
      0 => screenPoint,
      1 => Offset(screenPoint.dy, unrotatedSize.height - screenPoint.dx),
      2 => Offset(
        unrotatedSize.width - screenPoint.dx,
        unrotatedSize.height - screenPoint.dy,
      ),
      3 => Offset(unrotatedSize.width - screenPoint.dy, screenPoint.dx),
      _ => screenPoint,
    };
  }
}
