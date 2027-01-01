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

      final pageHeight = doc.page(pageIndex).mediaBox.height;
      final rgb = shape.colorValue & 0x00FFFFFF;
      final fillRgb = shape.filled ? rgb : null;

      switch (shape.type) {
        case MarkupTool.rectangle:
          final rect = _toPdfUserRect(shape, pageHeight);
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
          final rect = _toPdfUserRect(shape, pageHeight);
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
          final start = (shape.x1, pageHeight - shape.y1);
          final end = (shape.x2, pageHeight - shape.y2);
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
        case MarkupTool.none:
        case MarkupTool.select:
          break;
      }
    }
  }
}

PdfRect _toPdfUserRect(MarkupShape shape, double pageHeight) {
  final left = shape.left;
  final right = shape.right;
  final bottom = pageHeight - shape.bottom;
  final top = pageHeight - shape.top;
  return PdfRect(left, bottom, right, top);
}
