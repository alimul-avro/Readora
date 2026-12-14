import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:readora/markup/markup_coordinates.dart';

void main() {
  group('MarkupCoordinates', () {
    test('round-trips PDF <-> rendered <-> canvas across zoom and resize', () {
      const pdfW = 612.0;
      const pdfH = 792.0;

      for (final scale in [0.5, 1.0, 1.75, 3.0]) {
        final rect = Rect.fromLTWH(24, 48, pdfW * scale, pdfH * scale);
        final local = Offset(153 * scale, 396 * scale);
        final pdf = MarkupCoordinates.renderedLocalToPdf(
          localPosition: local,
          renderedPageSize: rect.size,
          pdfWidth: pdfW,
          pdfHeight: pdfH,
        );
        expect(pdf.dx, closeTo(153.0, 0.01));
        expect(pdf.dy, closeTo(396.0, 0.01));

        final canvas = MarkupCoordinates.pdfToCanvas(
          pdfX: pdf.dx,
          pdfY: pdf.dy,
          pageRect: rect,
          pdfWidth: pdfW,
          pdfHeight: pdfH,
        );
        expect(canvas.dx, closeTo(rect.left + local.dx, 0.01));
        expect(canvas.dy, closeTo(rect.top + local.dy, 0.01));
      }
    });

    test('converts top-left PDF coordinates to bottom-left PDF user space', () {
      final user = MarkupCoordinates.pdfTopLeftToUserSpace(
        pdfX: 100,
        pdfY: 200,
        pdfHeight: 792,
      );
      expect(user.x, 100);
      expect(user.y, 592);
    });

    test(
      'round-trips screen <-> unrotated coordinates at 0, 90, 180, 270 deg',
      () {
        const size = Size(400, 600);
        const original = Offset(110, 230);

        for (var q = 0; q < 4; q++) {
          final rotated = MarkupCoordinates.unrotatedToRotatedScreen(
            point: original,
            unrotatedSize: size,
            quarterTurns: q,
          );
          final back = MarkupCoordinates.rotatedScreenToUnrotated(
            screenPoint: rotated,
            unrotatedSize: size,
            quarterTurns: q,
          );
          expect(back.dx, closeTo(original.dx, 0.001), reason: 'q=$q dx');
          expect(back.dy, closeTo(original.dy, 0.001), reason: 'q=$q dy');
        }
      },
    );
  });

  group('RotatedBox pointer coordinate verification (0°, 90°, 180°, 270°)', () {
    for (final q in [0, 1, 2, 3]) {
      testWidgets(
        'pointer tap maps accurately to PDF coordinates at ${q * 90}°',
        (tester) async {
          const unrotatedSize = Size(300, 400);
          const pdfW = 600.0;
          const pdfH = 800.0;
          const targetUnrotated = Offset(75, 100); // PDF (150, 200)

          Offset? capturedPdf;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: RotatedBox(
                    quarterTurns: q,
                    child: SizedBox(
                      width: unrotatedSize.width,
                      height: unrotatedSize.height,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (details) {
                          capturedPdf = MarkupCoordinates.renderedLocalToPdf(
                            localPosition: details.localPosition,
                            renderedPageSize: unrotatedSize,
                            pdfWidth: pdfW,
                            pdfHeight: pdfH,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          final screenTarget = MarkupCoordinates.unrotatedToRotatedScreen(
            point: targetUnrotated,
            unrotatedSize: unrotatedSize,
            quarterTurns: q,
          );
          await tester.tapAt(screenTarget);
          await tester.pump();

          expect(capturedPdf, isNotNull, reason: 'tap missed at ${q * 90}°');
          expect(
            capturedPdf!.dx,
            closeTo(150.0, 1.0),
            reason: 'x at ${q * 90}°',
          );
          expect(
            capturedPdf!.dy,
            closeTo(200.0, 1.0),
            reason: 'y at ${q * 90}°',
          );
        },
      );
    }
  });
}
