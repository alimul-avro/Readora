import 'dart:convert';
import 'dart:math' as math;

/// Available PDF markup interaction tools.
enum MarkupTool {
  none,
  select,
  rectangle,
  circle,
  line,
  pen,
  eraser;

  bool get isDrawingTool => this != none && this != select;

  /// Whether it makes a shape that is kept.
  bool get isShape => isDrawingTool && this != eraser;

  String get label => switch (this) {
    MarkupTool.none => 'Off',
    MarkupTool.select => 'Select',
    MarkupTool.rectangle => 'Rectangle',
    MarkupTool.circle => 'Circle',
    MarkupTool.line => 'Line',
    MarkupTool.pen => 'Pen',
    MarkupTool.eraser => 'Eraser',
  };

  static MarkupTool fromName(String? value) => MarkupTool.values.firstWhere(
    (t) => t.name == value,
    orElse: () => MarkupTool.rectangle,
  );
}

/// Named preset color entry for the markup palette.
class MarkupColorPreset {
  const MarkupColorPreset(this.name, this.argb);
  final String name;
  final int argb;
}

/// Default lightweight markup color palette.
abstract final class MarkupPalette {
  static const List<MarkupColorPreset> defaults = [
    MarkupColorPreset('Yellow', 0xFFEAB308),
    MarkupColorPreset('Red', 0xFFEF4444),
    MarkupColorPreset('Blue', 0xFF3B82F6),
    MarkupColorPreset('Green', 0xFF22C55E),
    MarkupColorPreset('Orange', 0xFFF97316),
  ];

  /// Additional swatches offered in the custom color picker.
  static const List<MarkupColorPreset> customSwatches = [
    MarkupColorPreset('Purple', 0xFFA855F7),
    MarkupColorPreset('Pink', 0xFFEC4899),
    MarkupColorPreset('Teal', 0xFF14B8A6),
    MarkupColorPreset('Indigo', 0xFF6366F1),
    MarkupColorPreset('Slate', 0xFF475569),
    MarkupColorPreset('Black', 0xFF111827),
  ];

  static const double minStrokeWidth = 1.0;
  static const double maxStrokeWidth = 8.0;
  static const double defaultStrokeWidth = 2.0;
  static const double defaultStrokeOpacity = 0.88;
  static const double defaultFillOpacity = 0.16;
}

/// A lightweight vector markup shape stored in PDF page coordinate space
/// (top-left origin, in PDF points `[0..page.width] x [0..page.height]`).
///
/// Storing coordinates in PDF page space ensures shapes stay aligned across
/// zooming, scrolling, display rotation, and window resizing.
class MarkupShape {
  const MarkupShape({
    required this.id,
    required this.page,
    required this.type,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.colorValue,
    this.strokeWidth = MarkupPalette.defaultStrokeWidth,
    this.filled = false,
    this.opacity = MarkupPalette.defaultStrokeOpacity,
    this.points = const [],
    this.pressures = const [],
  });

  final String id;

  /// One-based PDF page number.
  final int page;

  /// Shape geometry type (`rectangle`, `circle`, or `line`).
  final MarkupTool type;

  /// Start and end coordinates in PDF page points (top-left origin).
  final double x1;
  final double y1;
  final double x2;
  final double y2;

  /// ARGB 32-bit color value.
  final int colorValue;

  /// Stroke width in PDF points.
  final double strokeWidth;

  /// Whether rectangle/circle shapes render a subtle translucent fill.
  final bool filled;

  /// Stroke opacity (0.1..1.0).
  final double opacity;

  /// What the pen drew: x and y of each point in turn. The corners then hold all of them.
  final List<double> points;

  /// How hard a stylus was pressed at each point, from 0 to 1. Empty for anything else.
  final List<double> pressures;

  /// Another point of a pen that is still drawing. [points] must be a list of its own.
  MarkupShape extended(double x, double y, [double? pressure]) {
    if (_hypot(x - points[points.length - 2], y - points.last) < .6) {
      return this;
    }
    points
      ..add(x)
      ..add(y);
    if (pressures.isNotEmpty) pressures.add(pressure ?? pressures.last);
    return copyWith(
      x1: math.min(x1, x),
      y1: math.min(y1, y),
      x2: math.max(x2, x),
      y2: math.max(y2, y),
    );
  }

  /// As it is after its page, which is shown as [width] by [height], was turned clockwise.
  MarkupShape turned(int quarterTurns, double width, double height) {
    var shape = this;
    var high = height, wide = width;
    for (var turn = 0; turn < quarterTurns % 4; turn++) {
      final h = high;
      final corners = [h - shape.y1, shape.x1, h - shape.y2, shape.x2];
      final pen = shape.type == MarkupTool.pen;
      shape = shape.copyWith(
        x1: pen ? math.min(corners[0], corners[2]) : corners[0],
        y1: corners[1],
        x2: pen ? math.max(corners[0], corners[2]) : corners[2],
        y2: corners[3],
        points: [
          for (var i = 0; i + 1 < shape.points.length; i += 2) ...[
            h - shape.points[i + 1],
            shape.points[i],
          ],
        ],
      );
      high = wide;
      wide = h;
    }
    return shape;
  }

  double get left => math.min(x1, x2);
  double get top => math.min(y1, y2);
  double get right => math.max(x1, x2);
  double get bottom => math.max(y1, y2);
  double get width => right - left;
  double get height => bottom - top;

  /// Whether the shape is large enough to be persisted (avoids accidental
  /// single-click dust).
  bool get isSignificant => type == MarkupTool.pen
      ? points.length >= 4
      : _hypot(x2 - x1, y2 - y1) >= 4.0;

  static double _hypot(double dx, double dy) => math.sqrt(dx * dx + dy * dy);

  MarkupShape copyWith({
    String? id,
    int? page,
    MarkupTool? type,
    double? x1,
    double? y1,
    double? x2,
    double? y2,
    int? colorValue,
    double? strokeWidth,
    bool? filled,
    double? opacity,
    List<double>? points,
    List<double>? pressures,
  }) => MarkupShape(
    id: id ?? this.id,
    page: page ?? this.page,
    type: type ?? this.type,
    x1: x1 ?? this.x1,
    y1: y1 ?? this.y1,
    x2: x2 ?? this.x2,
    y2: y2 ?? this.y2,
    colorValue: colorValue ?? this.colorValue,
    strokeWidth: strokeWidth ?? this.strokeWidth,
    filled: filled ?? this.filled,
    opacity: opacity ?? this.opacity,
    points: points ?? this.points,
    pressures: pressures ?? this.pressures,
  );

  /// What is left after an eraser of [radius] was at [px], [py]: this shape itself when it wasn't
  /// touched, and the pieces of a line otherwise. Rectangles and circles go as a whole.
  List<MarkupShape> erased(double px, double py, double radius) {
    final reach = radius + strokeWidth / 2;
    if (type == MarkupTool.line || type == MarkupTool.pen) {
      final line = type == MarkupTool.line;
      final from = line ? [x1, y1, x2, y2] : points;
      if (px < left - reach ||
          px > right + reach ||
          py < top - reach ||
          py > bottom + reach) {
        return [this];
      }
      // Points close together, so that a long line can be cut anywhere.
      final dense = <(double, double, double)>[];
      double pressureAt(int i) => pressures.isEmpty ? 0 : pressures[i];
      for (var i = 0; i + 1 < from.length; i += 2) {
        final x = from[i], y = from[i + 1], pressure = pressureAt(i ~/ 2);
        if (i > 0) {
          final (lastX, lastY, lastPressure) = dense.last;
          if (_distanceToSegment(px, py, lastX, lastY, x, y) <= reach) {
            final steps = (_hypot(x - lastX, y - lastY) / (radius / 3)).ceil();
            for (var step = 1; step < steps; step++) {
              final t = step / steps;
              dense.add((
                lastX + (x - lastX) * t,
                lastY + (y - lastY) * t,
                lastPressure + (pressure - lastPressure) * t,
              ));
            }
          }
        }
        dense.add((x, y, pressure));
      }
      final pieces = <List<(double, double, double)>>[[]];
      for (final point in dense) {
        if (_hypot(point.$1 - px, point.$2 - py) <= reach) {
          if (pieces.last.isNotEmpty) pieces.add([]);
        } else {
          pieces.last.add(point);
        }
      }
      if (pieces.length == 1 && pieces.single.length == dense.length) {
        return [this];
      }
      return [
        for (final (index, piece) in pieces.indexed)
          if (piece.length > 1)
            if (_piece(piece, '$id.$index', line) case final part
                when part.isSignificant)
              part,
      ];
    }
    return hitTest(px, py, tolerance: radius) ? const [] : [this];
  }

  MarkupShape _piece(
    List<(double, double, double)> piece,
    String id,
    bool line,
  ) => line
      ? copyWith(
          id: id,
          x1: piece.first.$1,
          y1: piece.first.$2,
          x2: piece.last.$1,
          y2: piece.last.$2,
        )
      : copyWith(
          id: id,
          x1: piece.map((p) => p.$1).reduce(math.min),
          y1: piece.map((p) => p.$2).reduce(math.min),
          x2: piece.map((p) => p.$1).reduce(math.max),
          y2: piece.map((p) => p.$2).reduce(math.max),
          points: [
            for (final (x, y, _) in piece) ...[x, y],
          ],
          pressures: pressures.isEmpty
              ? const []
              : [for (final (_, _, pressure) in piece) pressure],
        );

  /// Geometric hit test in PDF page coordinate space.
  bool hitTest(double px, double py, {double tolerance = 8.0}) {
    final pad = math.max(tolerance, strokeWidth * 1.5);
    switch (type) {
      case MarkupTool.rectangle:
        if (filled) {
          return px >= left - pad &&
              px <= right + pad &&
              py >= top - pad &&
              py <= bottom + pad;
        }
        final inOuter =
            px >= left - pad &&
            px <= right + pad &&
            py >= top - pad &&
            py <= bottom + pad;
        final inInner =
            px > left + pad &&
            px < right - pad &&
            py > top + pad &&
            py < bottom - pad;
        return inOuter && !inInner;

      case MarkupTool.circle:
        final rx = width / 2;
        final ry = height / 2;
        if (rx < 1 || ry < 1) {
          return _hypot(px - left, py - top) <= pad;
        }
        final cx = left + rx;
        final cy = top + ry;
        final dx = px - cx;
        final dy = py - cy;
        final outerRx = rx + pad;
        final outerRy = ry + pad;
        final outerDist =
            (dx * dx) / (outerRx * outerRx) + (dy * dy) / (outerRy * outerRy);
        if (outerDist > 1.0) return false;
        if (filled) return true;
        final innerRx = math.max(1.0, rx - pad);
        final innerRy = math.max(1.0, ry - pad);
        if (rx <= pad || ry <= pad) return true;
        final innerDist =
            (dx * dx) / (innerRx * innerRx) + (dy * dy) / (innerRy * innerRy);
        return innerDist >= 1.0;

      case MarkupTool.line:
        return _distanceToSegment(px, py, x1, y1, x2, y2) <= pad;

      case MarkupTool.pen:
        for (var i = 0; i + 3 < points.length; i += 2) {
          if (_distanceToSegment(
                px,
                py,
                points[i],
                points[i + 1],
                points[i + 2],
                points[i + 3],
              ) <=
              pad) {
            return true;
          }
        }
        return false;

      case MarkupTool.none:
      case MarkupTool.select:
      case MarkupTool.eraser:
        return false;
    }
  }

  static double _distanceToSegment(
    double px,
    double py,
    double x1,
    double y1,
    double x2,
    double y2,
  ) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    final lenSq = dx * dx + dy * dy;
    if (lenSq == 0) return _hypot(px - x1, py - y1);
    final t = (((px - x1) * dx + (py - y1) * dy) / lenSq).clamp(0.0, 1.0);
    final projX = x1 + t * dx;
    final projY = y1 + t * dy;
    return _hypot(px - projX, py - projY);
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'page': page,
    'type': type.name,
    'x1': x1,
    'y1': y1,
    'x2': x2,
    'y2': y2,
    'color': colorValue,
    'strokeWidth': strokeWidth,
    'filled': filled,
    'opacity': opacity,
    if (points.isNotEmpty)
      'points': [for (final point in points) (point * 10).roundToDouble() / 10],
    if (pressures.isNotEmpty)
      'pressures': [for (final p in pressures) (p * 100).roundToDouble() / 100],
  };

  String encode() => jsonEncode(toJson());

  static MarkupShape? decode(String raw) {
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final id = map['id'] as String?;
      final page = (map['page'] as num?)?.toInt();
      final type = MarkupTool.fromName(map['type'] as String?);
      if (id == null || page == null || page < 1 || !type.isShape) {
        return null;
      }
      final points = [
        for (final point in map['points'] as List? ?? const [])
          (point as num).toDouble(),
      ];
      final pressures = [
        for (final pressure in map['pressures'] as List? ?? const [])
          (pressure as num).toDouble(),
      ];
      if (type == MarkupTool.pen &&
          (points.length < 4 || points.length.isOdd)) {
        return null;
      }
      return MarkupShape(
        id: id,
        page: page,
        type: type,
        x1: (map['x1'] as num).toDouble(),
        y1: (map['y1'] as num).toDouble(),
        x2: (map['x2'] as num).toDouble(),
        y2: (map['y2'] as num).toDouble(),
        colorValue: (map['color'] as num).toInt(),
        strokeWidth:
            ((map['strokeWidth'] as num?)?.toDouble() ??
                    MarkupPalette.defaultStrokeWidth)
                .clamp(
                  MarkupPalette.minStrokeWidth,
                  MarkupPalette.maxStrokeWidth,
                ),
        filled: map['filled'] == true,
        opacity:
            ((map['opacity'] as num?)?.toDouble() ??
                    MarkupPalette.defaultStrokeOpacity)
                .clamp(0.1, 1.0),
        points: points,
        pressures: pressures.length * 2 == points.length ? pressures : const [],
      );
    } catch (_) {
      return null;
    }
  }
}
