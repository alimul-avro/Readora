import 'dart:math' as math;

import 'package:pdf_document/pdf_document.dart';

import '../bookmarks/outline_change.dart';
import '../bookmarks/pdf_append.dart';
import 'markup_models.dart';

/// Adds the drawn shapes as standard PDF annotations (`/Square`, `/Circle`, `/Line`).
class MarkupChange extends PdfChange {
  const MarkupChange(this.encodedShapes);

  final List<String> encodedShapes;

  @override
  void apply(PdfDocument doc, PdfEditor editor, OutlineSnapshot outline) {
    final pageCount = doc.pageCount;
    for (final raw in encodedShapes) {
      final shape = MarkupShape.decode(raw);
      if (shape == null || !shape.isSignificant) continue;
      final pageIndex = shape.page - 1;
      if (pageIndex < 0 || pageIndex >= pageCount) continue;

      final page = doc.page(pageIndex);
      final rgb = shape.colorValue & 0x00FFFFFF;
      final fillRgb = shape.filled ? rgb : null;

      switch (shape.type) {
        case MarkupTool.rectangle:
          final rect = _toPdfUserRect(page, shape);
          editor.addSquare(
            pageIndex,
            rect,
            strokeColor: rgb,
            strokeWidth: shape.strokeWidth,
            fillColor: fillRgb,
            opacity: shape.opacity,
            name: shape.id,
          );
        case MarkupTool.circle:
          final rect = _toPdfUserRect(page, shape);
          editor.addCircle(
            pageIndex,
            rect,
            strokeColor: rgb,
            strokeWidth: shape.strokeWidth,
            fillColor: fillRgb,
            opacity: shape.opacity,
            name: shape.id,
          );
        case MarkupTool.line:
          final start = _toUserSpace(page, shape.x1, shape.y1);
          final end = _toUserSpace(page, shape.x2, shape.y2);
          if (start != end) {
            editor.addLine(
              pageIndex,
              start,
              end,
              strokeColor: rgb,
              strokeWidth: shape.strokeWidth,
              opacity: shape.opacity,
              name: shape.id,
            );
          }
        case MarkupTool.pen:
          editor.addInk(
            pageIndex,
            [
              [
                for (var i = 0; i + 1 < shape.points.length; i += 2)
                  _toUserSpace(page, shape.points[i], shape.points[i + 1]),
              ],
            ],
            color: rgb,
            strokeWidth: shape.strokeWidth,
            opacity: shape.opacity,
            name: shape.id,
            pressures: shape.pressures.isEmpty ? null : [shape.pressures],
          );
        case MarkupTool.none:
        case MarkupTool.select:
        case MarkupTool.eraser:
          break;
      }
    }
  }
}

/// Shapes are placed on the page as it is shown. The PDF counts from the lower left corner of the
/// page before it is turned.
(double, double) _toUserSpace(PdfPage page, double x, double y) {
  final box = page.cropBox;
  return switch (page.rotation % 360) {
    90 => (box.left + y, box.bottom + x),
    180 => (box.right - x, box.bottom + y),
    270 => (box.right - y, box.top - x),
    _ => (box.left + x, box.top - y),
  };
}

PdfRect _toPdfUserRect(PdfPage page, MarkupShape shape) {
  final (x1, y1) = _toUserSpace(page, shape.left, shape.top);
  final (x2, y2) = _toUserSpace(page, shape.right, shape.bottom);
  return PdfRect(
    math.min(x1, x2),
    math.min(y1, y2),
    math.max(x1, x2),
    math.max(y1, y2),
  );
}
