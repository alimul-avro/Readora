import 'dart:isolate';
import 'dart:typed_data';

import 'package:pdf_document/pdf_document.dart';

import 'markup_models.dart';

/// Plain-data request for embedding markup shapes into a new PDF copy inside a
/// worker isolate. Never holds UI state, timers, or BuildContext.
class MarkupExportRequest {
  const MarkupExportRequest({
    required this.pdfBytes,
    required this.encodedShapes,
  });

  final Uint8List pdfBytes;
  final List<String> encodedShapes;
}

/// Top-level isolate entry point so the closure only captures [request].
Future<Uint8List> exportMarkupToPdfInIsolate(MarkupExportRequest request) =>
    Isolate.run(() => applyMarkupExport(request));

/// Pure function that opens [request.pdfBytes], embeds all valid shapes as
/// standard PDF annotations (`/Square`, `/Circle`, `/Line`), verifies the
/// resulting PDF can be reopened, and returns the candidate bytes.
///
/// The original PDF is never modified by this function.
Uint8List applyMarkupExport(MarkupExportRequest request) {
  final doc = PdfDocument.open(request.pdfBytes);
  if (doc.cos.isEncrypted) {
    throw UnsupportedError('Encrypted PDFs cannot have markup embedded.');
  }
  if (PdfSignature.of(doc).isNotEmpty) {
    throw UnsupportedError('Signed PDFs cannot have markup embedded.');
  }
  final editor = PdfEditor(doc);
  final pageCount = doc.pageCount;

  for (final raw in request.encodedShapes) {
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

  final output = editor.save();
  // Verify the exported PDF opens cleanly with the same page count.
  final verified = PdfDocument.open(output);
  if (verified.pageCount != pageCount) {
    throw StateError('Exported PDF page count verification failed.');
  }
  return output;
}

PdfRect _toPdfUserRect(MarkupShape shape, double pageHeight) {
  final left = shape.left;
  final right = shape.right;
  final bottom = pageHeight - shape.bottom;
  final top = pageHeight - shape.top;
  return PdfRect(left, bottom, right, top);
}
