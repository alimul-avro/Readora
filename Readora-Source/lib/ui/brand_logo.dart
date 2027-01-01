import 'package:material_ui/material_ui.dart' hide Text;

import 'language.dart';

/// Official **Concept A — Lumina Fold** brand mark and wordmark lockups for
/// Readora. Renders cleanly as resolution-independent vectors on both light
/// and dark surfaces across Windows and Android.
class LuminaFoldMark extends StatelessWidget {
  const LuminaFoldMark({
    super.key,
    this.size = 32,
    this.withTile = true,
    this.monochrome = false,
  });

  final double size;
  final bool withTile;
  final bool monochrome;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _LuminaFoldPainter(
          isDark: isDark,
          withTile: withTile,
          monochrome: monochrome,
          monoColor: Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

/// Horizontal lockup pairing the Concept A — Lumina Fold mark with the
/// refined geometric "Readora" wordmark.
class ReadoraWordmark extends StatelessWidget {
  const ReadoraWordmark({
    super.key,
    this.iconSize = 30,
    this.fontSize = 19,
    this.showSubtitle = false,
  });

  final double iconSize;
  final double fontSize;
  final bool showSubtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LuminaFoldMark(size: iconSize),
        SizedBox(width: iconSize * 0.32),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Readora',
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.45,
                height: 1.05,
                color: scheme.onSurface,
              ),
            ),
            if (showSubtitle)
              Text(
                'Your Reading. Your Way.',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.05,
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _LuminaFoldPainter extends CustomPainter {
  const _LuminaFoldPainter({
    required this.isDark,
    required this.withTile,
    required this.monochrome,
    required this.monoColor,
  });

  final bool isDark;
  final bool withTile;
  final bool monochrome;
  final Color monoColor;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    if (withTile && !monochrome) {
      final pad = s * 0.03;
      final rect = Rect.fromLTWH(pad, pad, s - pad * 2, s - pad * 2);
      final rrect = RRect.fromRectAndRadius(
        rect,
        Radius.circular(rect.width * 0.24),
      );
      final bgPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDark
              ? const [Color(0xFF172030), Color(0xFF0A0F18)]
              : const [Color(0xFFFFFFFF), Color(0xFFEAF0FA)],
        ).createShader(rect);
      canvas.drawRRect(rrect, bgPaint);

      final rimPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (s * 0.018).clamp(0.8, 1.5)
        ..color = isDark ? const Color(0x40FFFFFF) : const Color(0xCCFFFFFF);
      canvas.drawRRect(rrect, rimPaint);
    }

    final mPad = withTile ? s * 0.19 : s * 0.06;
    final mw = s - mPad * 2;
    final ox = mPad;
    final oy = mPad;
    Offset p(double nx, double ny) => Offset(ox + nx * mw, oy + ny * mw);

    // 1. Coral-crimson bookmark ribbon notch
    final ribbon = Path()
      ..moveTo(p(0.21, 0.72).dx, p(0.21, 0.72).dy)
      ..lineTo(p(0.37, 0.72).dx, p(0.37, 0.72).dy)
      ..lineTo(p(0.37, 0.96).dx, p(0.37, 0.96).dy)
      ..lineTo(p(0.29, 0.89).dx, p(0.29, 0.89).dy)
      ..lineTo(p(0.21, 0.96).dx, p(0.21, 0.96).dy)
      ..close();
    canvas.drawPath(
      ribbon,
      Paint()
        ..color = monochrome
            ? monoColor.withValues(alpha: 0.75)
            : const Color(0xFFFF3B30),
    );

    // 2. Sapphire geometric "R" stem + upper bowl
    final rRadius = mw * 0.055;
    final rPath = Path()
      ..moveTo(p(0.14, 0.82).dx + rRadius, p(0.14, 0.82).dy)
      ..arcToPoint(
        Offset(p(0.14, 0.82).dx, p(0.14, 0.82).dy - rRadius),
        radius: Radius.circular(rRadius),
      )
      ..lineTo(p(0.14, 0.07).dx, p(0.14, 0.07).dy + rRadius)
      ..arcToPoint(
        Offset(p(0.14, 0.07).dx + rRadius, p(0.14, 0.07).dy),
        radius: Radius.circular(rRadius),
      )
      ..lineTo(p(0.57, 0.07).dx, p(0.57, 0.07).dy)
      ..arcTo(
        Rect.fromLTWH(ox + 0.28 * mw, oy + 0.07 * mw, 0.58 * mw, 0.50 * mw),
        -1.5707963,
        3.1415926,
        false,
      )
      ..lineTo(p(0.44, 0.57).dx, p(0.44, 0.57).dy)
      ..lineTo(p(0.44, 0.82).dx, p(0.44, 0.82).dy - rRadius)
      ..arcToPoint(
        Offset(p(0.44, 0.82).dx - rRadius, p(0.44, 0.82).dy),
        radius: Radius.circular(rRadius),
      )
      ..close();

    final rPaint = Paint();
    if (monochrome) {
      rPaint.color = monoColor;
    } else {
      rPaint.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: const [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
      ).createShader(Rect.fromLTWH(ox, oy, mw, mw));
    }
    canvas.drawPath(rPath, rPaint);

    // 3. Optical translucent glass folded wing
    final fold = Path()
      ..moveTo(p(0.44, 0.34).dx, p(0.44, 0.34).dy)
      ..lineTo(p(0.88, 0.82).dx, p(0.88, 0.82).dy)
      ..lineTo(p(0.54, 0.82).dx, p(0.54, 0.82).dy)
      ..lineTo(p(0.44, 0.71).dx, p(0.44, 0.71).dy)
      ..close();
    final foldPaint = Paint();
    if (monochrome) {
      foldPaint.color = monoColor.withValues(alpha: 0.55);
    } else {
      foldPaint.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: const [Color(0xE8E8F4FF), Color(0xD08AC2FC)],
      ).createShader(Rect.fromLTWH(ox, oy, mw, mw));
    }
    canvas.drawPath(fold, foldPaint);

    if (!monochrome) {
      canvas.drawPath(
        fold,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (mw * 0.015).clamp(0.6, 1.4)
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xCCFFFFFF),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LuminaFoldPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.withTile != withTile ||
      oldDelegate.monochrome != monochrome ||
      oldDelegate.monoColor != monoColor;
}
