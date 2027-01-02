import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../core/look.dart';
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
class MarkupPageOverlay extends StatefulWidget {
  const MarkupPageOverlay({
    super.key,
    required this.page,
    required this.pageRect,
    required this.controller,
  });

  final PdfPage page;
  final Rect pageRect;
  final MarkupController controller;

  @override
  State<MarkupPageOverlay> createState() => _MarkupPageOverlayState();
}

class _MarkupPageOverlayState extends State<MarkupPageOverlay> {
  PdfPage get page => widget.page;
  Rect get pageRect => widget.pageRect;
  MarkupController get controller => widget.controller;

  /// How hard the stylus is pressed now, from 0 to 1, or null for a finger or the mouse.
  double? _pressure;

  static bool _isStylus(PointerDeviceKind kind) =>
      kind == PointerDeviceKind.stylus ||
      kind == PointerDeviceKind.invertedStylus;

  /// Whether the button of the pen is held, or its other end is used. With the button held the
  /// gestures below don't start, so erasing goes by the pointer itself.
  bool _erases = false;

  void _stopErasing(PointerEvent _) {
    if (!_erases) return;
    _erases = false;
    controller.commitDraft();
  }

  void _feel(PointerEvent event) {
    if (event is PointerDownEvent) {
      _erases =
          Look.gesture('pen') == 'eraser' &&
          (event.kind == PointerDeviceKind.invertedStylus ||
              event.kind == PointerDeviceKind.stylus &&
                  event.buttons & kPrimaryStylusButton != 0);
    }
    if (_erases) {
      final pt = _toPdfCoords(event.localPosition);
      controller.eraseAt(page.pageNumber, pt.dx, pt.dy);
    }
    if (!_isStylus(event.kind)) {
      _pressure = null;
      return;
    }
    controller.sawStylus();
    final range = event.pressureMax - event.pressureMin;
    _pressure = range > 0
        ? ((event.pressure - event.pressureMin) / range).clamp(0.05, 1)
        : null;
  }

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
      return Listener(
        onPointerDown: _feel,
        onPointerMove: _feel,
        onPointerUp: _stopErasing,
        onPointerCancel: _stopErasing,
        onPointerHover: (event) {
          if (_isStylus(event.kind)) controller.sawStylus();
        },
        child: MouseRegion(
          cursor: cursor,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // The palm lies on the page while a stylus draws.
            supportedDevices: controller.stylusSeen
                ? const {
                    PointerDeviceKind.stylus,
                    PointerDeviceKind.invertedStylus,
                    PointerDeviceKind.mouse,
                  }
                : null,
            onPanStart: (details) {
              if (_erases) return;
              final pt = _toPdfCoords(details.localPosition);
              controller.beginDraft(
                page.pageNumber,
                pt.dx,
                pt.dy,
                pressure: _pressure,
              );
            },
            onPanUpdate: (details) {
              if (_erases) return;
              final pt = _toPdfCoords(details.localPosition);
              if (controller.tool == MarkupTool.eraser) {
                controller.eraseAt(page.pageNumber, pt.dx, pt.dy);
              } else {
                controller.updateDraft(pt.dx, pt.dy, pressure: _pressure);
              }
            },
            onPanEnd: (_) => controller.commitDraft(),
            onPanCancel: () => controller.cancelDraft(),
          ),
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
