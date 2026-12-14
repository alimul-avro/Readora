import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'markup_controller.dart';
import 'markup_coordinates.dart';
import 'markup_models.dart';

/// Transparent per-page gesture overlay placed by `pageOverlaysBuilder` ONLY
/// while markup mode is active.
///
/// - When a drawing tool (`rectangle`, `circle`, `line`) is active, single-finger
///   touch drag and mouse drag draw the shape directly in PDF page coordinates
///   without scrolling the viewer.
/// - When `select` is active, tapping selects/deselects existing shapes.
class MarkupPageOverlay extends StatelessWidget {
  const MarkupPageOverlay({
    super.key,
    required this.page,
    required this.pageRect,
    required this.controller,
  });

  final PdfPage page;
  final Rect pageRect;
  final MarkupController controller;

  Offset _toPdfCoords(Offset local) => MarkupCoordinates.renderedLocalToPdf(
    localPosition: local,
    renderedPageSize: pageRect.size,
    pdfWidth: page.width,
    pdfHeight: page.height,
  );

  @override
  Widget build(BuildContext context) {
    if (!controller.active) return const SizedBox.shrink();

    final isDrawing = controller.isDrawingToolActive;
    final cursor = isDrawing
        ? SystemMouseCursors.precise
        : SystemMouseCursors.click;

    if (isDrawing) {
      return MouseRegion(
        cursor: cursor,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) {
            final pt = _toPdfCoords(details.localPosition);
            controller.beginDraft(page.pageNumber, pt.dx, pt.dy);
          },
          onPanUpdate: (details) {
            final pt = _toPdfCoords(details.localPosition);
            controller.updateDraft(pt.dx, pt.dy);
          },
          onPanEnd: (_) => controller.commitDraft(),
          onPanCancel: () => controller.cancelDraft(),
        ),
      );
    }

    if (controller.tool == MarkupTool.select) {
      return MouseRegion(
        cursor: cursor,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: (details) {
            final pt = _toPdfCoords(details.localPosition);
            final tolerance = pageRect.width > 0
                ? (12.0 * page.width / pageRect.width).clamp(6.0, 24.0)
                : 10.0;
            controller.selectAt(
              page.pageNumber,
              pt.dx,
              pt.dy,
              tolerance: tolerance,
            );
          },
        ),
      );
    }

    return const SizedBox.shrink();
  }
}
