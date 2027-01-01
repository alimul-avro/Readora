import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/widgets.dart';

/// Where in a PDF something was found: one line for each page that has it.
class SearchTicks extends CustomPainter {
  const SearchTicks({
    required this.pages,
    required this.pageCount,
    required this.current,
    required this.color,
  });

  final Set<int> pages;
  final int pageCount;
  final int current;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (pageCount < 1) return;
    final high = math.max(2.0, math.min(6.0, size.height / pageCount));
    double top(int page) =>
        (page - 1) / pageCount * math.max(0, size.height - high);
    final drawn = <int>{};
    final paint = Paint()..color = color.withValues(alpha: .75);
    for (final page in pages) {
      final y = top(page);
      // Thousands of pages share a few hundred lines.
      if (!drawn.add(y.round())) continue;
      canvas.drawRect(Rect.fromLTWH(size.width - 6, y, 6, high), paint);
    }
    canvas.drawRect(
      Rect.fromLTWH(size.width - 10, top(current), 10, high),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(SearchTicks old) =>
      old.current != current ||
      old.pageCount != pageCount ||
      old.color != color ||
      !setEquals(old.pages, pages);
}
