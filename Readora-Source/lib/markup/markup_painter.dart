import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'markup_controller.dart';
import 'markup_coordinates.dart';
import 'markup_models.dart';

/// Paints persisted and in-progress markup shapes directly onto the pdfrx page
/// canvas. Because drawing runs in `PdfViewerParams.pagePaintCallbacks`, shapes
/// stay locked to PDF page coordinates across zoom, scroll, rotation, and resize
/// with zero widget overhead per shape.
void paintPageMarkup(
  Canvas canvas,
  Rect pageRect,
  PdfPage page,
  MarkupController controller,
) {
  if (page.width <= 0 || page.height <= 0) return;
  final shapes = controller.shapesForPage(page.pageNumber);
  final draft = controller.draft;
  final hasDraftHere = draft != null && draft.page == page.pageNumber;
  if (shapes.isEmpty && !hasDraftHere) return;

  final sx = pageRect.width / page.width;
  final sy = pageRect.height / page.height;
  final strokeScale = (sx + sy) * 0.5;

  canvas.save();
  canvas.clipRect(pageRect);

  for (final shape in shapes) {
    _paintShape(
      canvas,
      pageRect,
      page.width,
      page.height,
      strokeScale,
      shape,
      selected: shape.id == controller.selectedId,
      isDraft: false,
    );
  }
  if (hasDraftHere) {
    _paintShape(
      canvas,
      pageRect,
      page.width,
      page.height,
      strokeScale,
      draft,
      selected: false,
      isDraft: true,
    );
  }

  canvas.restore();
}

void _paintShape(
  Canvas canvas,
  Rect pageRect,
  double pdfWidth,
  double pdfHeight,
  double strokeScale,
  MarkupShape shape, {
  required bool selected,
  required bool isDraft,
}) {
  final baseColor = Color(shape.colorValue);
  final p1 = MarkupCoordinates.pdfToCanvas(
    pdfX: shape.x1,
    pdfY: shape.y1,
    pageRect: pageRect,
    pdfWidth: pdfWidth,
    pdfHeight: pdfHeight,
  );
  final p2 = MarkupCoordinates.pdfToCanvas(
    pdfX: shape.x2,
    pdfY: shape.y2,
    pageRect: pageRect,
    pdfWidth: pdfWidth,
    pdfHeight: pdfHeight,
  );
  final rect = Rect.fromPoints(p1, p2);

  final strokePaint = Paint()
    ..color = baseColor.withValues(
      alpha: isDraft ? (shape.opacity * 0.75) : shape.opacity,
    )
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1.0, shape.strokeWidth * strokeScale)
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  final fillPaint = shape.filled && shape.type != MarkupTool.line
      ? (Paint()
          ..color = baseColor.withValues(
            alpha: MarkupPalette.defaultFillOpacity,
          )
          ..style = PaintingStyle.fill)
      : null;

  switch (shape.type) {
    case MarkupTool.rectangle:
      if (fillPaint != null) canvas.drawRect(rect, fillPaint);
      canvas.drawRect(rect, strokePaint);
    case MarkupTool.circle:
      if (fillPaint != null) canvas.drawOval(rect, fillPaint);
      canvas.drawOval(rect, strokePaint);
    case MarkupTool.line:
      canvas.drawLine(p1, p2, strokePaint);
    case MarkupTool.pen:
      final path = Path();
      for (var i = 0; i + 1 < shape.points.length; i += 2) {
        final point = MarkupCoordinates.pdfToCanvas(
          pdfX: shape.points[i],
          pdfY: shape.points[i + 1],
          pageRect: pageRect,
          pdfWidth: pdfWidth,
          pdfHeight: pdfHeight,
        );
        if (i == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      canvas.drawPath(path, strokePaint);
    case MarkupTool.none:
    case MarkupTool.select:
      return;
  }

  if (selected) {
    final selectionRect = rect.inflate(4.0);
    final halo = Paint()
      ..color = const Color(0xFF2563EB)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawRect(selectionRect, halo);

    final handlePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final handleBorder = Paint()
      ..color = const Color(0xFF2563EB)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    for (final corner in [
      selectionRect.topLeft,
      selectionRect.topRight,
      selectionRect.bottomLeft,
      selectionRect.bottomRight,
    ]) {
      canvas.drawCircle(corner, 4.0, handlePaint);
      canvas.drawCircle(corner, 4.0, handleBorder);
    }
  }
}
