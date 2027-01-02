import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/look.dart';
import '../core/preferences.dart';

/// Visual reading filters applied strictly to the rendered PDF viewport.
///
/// Never mutates the source PDF and never wraps toolbar, bookmark panel,
/// dialogs, or overlays.
enum PdfReadingFilter {
  normal('Normal', Icons.wb_sunny_outlined),
  smartDark('Smart Dark', Icons.dark_mode_outlined),
  inverted('Inverted', Icons.invert_colors),
  warm('Warm', Icons.local_fire_department_outlined),
  grayscale('Grayscale', Icons.filter_b_and_w),
  cream('Cream paper', Icons.description_outlined, 0xFFFBF5E6, 0xFF1E1A14),
  sepia('Sepia', Icons.auto_stories_outlined, 0xFFF1E3C8, 0xFF3B2A1A),
  softGray('Soft gray', Icons.cloud_outlined, 0xFFDCDDE0, 0xFF1C1D20),
  green('Soft green', Icons.eco_outlined, 0xFFDCEBD8, 0xFF16241A),
  blue('Soft blue', Icons.water_drop_outlined, 0xFFDDE8F4, 0xFF14202E),
  rose('Soft rose', Icons.local_florist_outlined, 0xFFF6E2E0, 0xFF2C1719),
  contrast('Strong contrast', Icons.contrast),
  eInk('Like e-ink', Icons.chrome_reader_mode_outlined),
  black('True black', Icons.brightness_2_outlined, 0xFF000000, 0xFFE6E6E6),
  midnight('Midnight blue', Icons.nights_stay_outlined, 0xFF0E1A2E, 0xFFD5E0F0),
  forest('Forest night', Icons.forest_outlined, 0xFF0F1D16, 0xFFCFE3D4),
  amber('Amber night', Icons.wb_twilight_outlined, 0xFF120B02, 0xFFFFB454),
  red('Red night', Icons.bedtime_outlined, 0xFF0A0000, 0xFFD9483B);

  const PdfReadingFilter(
    this.label,
    this.icon, [
    this._paper = 0,
    this._ink = 0,
  ]);

  final String label;
  final IconData icon;

  /// What white and black of the page become, for the modes that are made from these two.
  final int _paper;
  final int _ink;

  /// For reading in the dark.
  bool get dark => switch (this) {
    smartDark ||
    inverted ||
    black ||
    midnight ||
    forest ||
    amber ||
    red => true,
    _ => false,
  };

  PdfReadingFilter get next => values[(index + 1) % values.length];

  static PdfReadingFilter fromName(String? raw) {
    for (final value in PdfReadingFilter.values) {
      if (value.name == raw) return value;
    }
    return PdfReadingFilter.normal;
  }
}

/// A reading mode that the person made from two colors.
typedef OwnColors = ({int paper, int ink});

/// How the pages look: the reading mode and what is changed on top of it.
class ReadingFilterSettings {
  const ReadingFilterSettings({
    this.brightness = defaultBrightness,
    this.filter = PdfReadingFilter.normal,
    this.own,
    this.strength = 1,
    this.contrast = 1,
    this.warmth = 0,
    this.lessBlue = 0,
    this.clean = false,
  });

  /// Reads what [code] wrote, also when a person typed it. Null when it isn't one.
  static ReadingFilterSettings? fromCode(String code) {
    final List<int> b;
    try {
      b = base64Url.decode(base64Url.normalize(code.trim()));
    } on FormatException {
      return null;
    }
    if (b.length != 15 || b[0] != 1 || _sum(b.take(14)) != b[14]) return null;
    if (b[1] >= PdfReadingFilter.values.length) return null;
    return ReadingFilterSettings(
      filter: PdfReadingFilter.values[b[1]],
      strength: (b[3] / 100).clamp(0, 1),
      warmth: (b[5] / 100 - 1).clamp(-1, 1),
      lessBlue: (b[6] / 100).clamp(0, 1),
      clean: b[7] & 1 != 0,
      own: b[7] & 2 == 0
          ? null
          : (
              paper: b[8] << 16 | b[9] << 8 | b[10],
              ink: b[11] << 16 | b[12] << 8 | b[13],
            ),
    ).copyWith(brightness: b[2] / 100, contrast: b[4] / 100);
  }

  static int _sum(Iterable<int> bytes) =>
      bytes.fold(7, (sum, byte) => (sum * 31 + byte) & 0xFF);

  /// Everything in 20 letters, to store it or to share it.
  String get code {
    final bytes = [
      1,
      filter.index,
      (brightness * 100).round(),
      (strength * 100).round(),
      (contrast * 100).round(),
      (warmth * 100).round() + 100,
      (lessBlue * 100).round(),
      (clean ? 1 : 0) | (own == null ? 0 : 2),
      for (final color in [own?.paper ?? 0, own?.ink ?? 0])
        for (final shift in const [16, 8, 0]) color >> shift & 0xFF,
    ];
    return base64Url.encode([...bytes, _sum(bytes)]);
  }

  static const double minBrightness = 0.45;
  static const double maxBrightness = 1.35;
  static const double defaultBrightness = 1.0;

  static const double minContrast = .6, maxContrast = 1.8;

  final double brightness;
  final PdfReadingFilter filter;

  /// Used instead of [filter] when it isn't null.
  final OwnColors? own;

  /// How much of the mode is used, from 0 to 1.
  final double strength;
  final double contrast;

  /// From -1, which is cool, to 1.
  final double warmth;
  final double lessBlue;

  /// Takes the colors off letters, so that they get plainly black.
  final bool clean;

  bool get isDefault =>
      (brightness - defaultBrightness).abs() < 0.005 && _isPlain;

  bool get _isPlain =>
      own == null &&
      (filter == PdfReadingFilter.normal || strength < .005) &&
      (contrast - 1).abs() < .005 &&
      warmth.abs() < .005 &&
      lessBlue < .005 &&
      !clean;

  bool get dark => switch (own) {
    final own? => _light(own.paper) < _light(own.ink),
    null => filter.dark,
  };

  static double _light(int color) =>
      _seen[0] * (color >> 16 & 0xFF) +
      _seen[1] * (color >> 8 & 0xFF) +
      _seen[2] * (color & 0xFF);

  ReadingFilterSettings copyWith({
    double? brightness,
    PdfReadingFilter? filter,
    OwnColors? own,
    double? strength,
    double? contrast,
    double? warmth,
    double? lessBlue,
    bool? clean,
  }) => ReadingFilterSettings(
    brightness: (brightness ?? this.brightness).clamp(
      minBrightness,
      maxBrightness,
    ),
    filter: filter ?? this.filter,
    // Choosing one of the usual modes leaves the own colors.
    own: own ?? (filter == null ? this.own : null),
    strength: strength ?? this.strength,
    contrast: (contrast ?? this.contrast).clamp(minContrast, maxContrast),
    warmth: warmth ?? this.warmth,
    lessBlue: lessBlue ?? this.lessBlue,
    clean: clean ?? this.clean,
  );

  /// Builds a combined 5x4 color matrix for [ColorFiltered], returning `null`
  /// when no transformation is needed (zero GPU overhead in default mode).
  ColorFilter? buildColorFilter({int help = 0}) =>
      switch (colorMatrix(help: help)) {
        final matrix? => ColorFilter.matrix(matrix),
        null => null,
      };

  /// [help] is 1 for people who mix up red and green, and 2 for blue and yellow.
  List<double>? colorMatrix({int help = 0}) {
    if (isDefault && help == 0) return null;
    final b = brightness.clamp(minBrightness, maxBrightness);
    var matrix = _isPlain ? identity : _mode;
    if (help != 0) matrix = _after(matrix, _colorHelp(help));
    if (clean) matrix = _after(matrix, _withoutColorNoise);
    if ((contrast - 1).abs() >= .005) {
      matrix = _after(_strong(contrast, around: 128), matrix);
    }
    if (warmth.abs() >= .005 || lessBlue >= .005) {
      final w = math.max(0.0, warmth), cool = math.max(0.0, -warmth);
      matrix = _after(
        _scale(
          1 - .25 * cool,
          (1 - .12 * w - .07 * cool) * (1 - .28 * lessBlue),
          (1 - .42 * w) * (1 - .85 * lessBlue),
        ),
        matrix,
      );
    }
    return (b - 1.0).abs() < 0.005 ? matrix : _scaleBrightness(matrix, b);
  }

  static const identity = <double>[
    1, 0, 0, 0, 0, //
    0, 1, 0, 0, 0, //
    0, 0, 1, 0, 0, //
    0, 0, 0, 1, 0, //
  ];

  List<double> get _mode {
    final full = switch (own) {
      final own? when dark => _night(own.paper, own.ink),
      final own? => _tint(own.paper, own.ink),
      null => _matrixForFilter(filter),
    };
    return strength >= .995 ? full : between(identity, full, strength);
  }

  /// A matrix on the way from [a] to [b].
  static List<double> between(List<double> a, List<double> b, double way) => [
    for (var i = 0; i < 20; i++) a[i] + (b[i] - a[i]) * way,
  ];

  /// What makes a picture look as it is once it goes through a dark mode. Null in the other
  /// modes, and where the mode leaves only one color.
  List<double>? pictureMatrix() {
    if (!dark || _isPlain) return null;
    final m = _mode;
    double at(int row, int column) => m[row * 5 + column];
    double minor(int r, int c) {
      final rows = [0, 1, 2]..remove(r), columns = [0, 1, 2]..remove(c);
      return at(rows[0], columns[0]) * at(rows[1], columns[1]) -
          at(rows[0], columns[1]) * at(rows[1], columns[0]);
    }

    final size =
        at(0, 0) * minor(0, 0) -
        at(0, 1) * minor(0, 1) +
        at(0, 2) * minor(0, 2);
    if (size.abs() < .02) return null;
    final back = [
      for (var row = 0; row < 3; row++)
        for (var column = 0; column < 3; column++)
          ((row + column).isEven ? 1 : -1) * minor(column, row) / size,
    ];
    return [
      for (var row = 0; row < 3; row++) ...[
        for (var column = 0; column < 3; column++) back[row * 3 + column],
        0.0,
        -[for (var i = 0; i < 3; i++) back[row * 3 + i] * m[i * 5 + 4]]
            .reduce((a, b) => a + b),
      ],
      0, 0, 0, 1, 0, //
    ];
  }

  /// First [b], then [a].
  static List<double> _after(List<double> a, List<double> b) => [
    for (var row = 0; row < 3; row++)
      for (var column = 0; column < 5; column++)
        a[row * 5] * b[column] +
            a[row * 5 + 1] * b[5 + column] +
            a[row * 5 + 2] * b[10 + column] +
            (column == 4 ? a[row * 5 + 4] : 0),
    0, 0, 0, 1, 0, //
  ];

  static List<double> _scale(double r, double g, double b) => [
    r, 0, 0, 0, 0, //
    0, g, 0, 0, 0, //
    0, 0, b, 0, 0, //
    0, 0, 0, 1, 0, //
  ];

  /// Scans and some fonts have colored edges around black letters.
  static final List<double> _withoutColorNoise = _after(
    _strong(1.25),
    between(_matrixForFilter(PdfReadingFilter.grayscale), identity, .25),
  );

  /// Moves the difference that isn't seen into colors that are seen.
  static List<double> _colorHelp(int kind) {
    final seen = kind == 1
        ? const [.367, .861, -.228, .280, .673, .047, -.012, .043, .969]
        : const [1.256, -.077, -.179, -.078, .931, .148, .005, .691, .304];
    final move = kind == 1
        ? const [0, 0, 0, .7, 1, 0, .7, 0, 1]
        : const [1, 0, .7, 0, 1, .7, 0, 0, 0];
    return [
      for (var row = 0; row < 3; row++) ...[
        for (var column = 0; column < 3; column++)
          (row == column ? 1.0 : 0.0) +
              [
                for (var i = 0; i < 3; i++)
                  move[row * 3 + i] *
                      ((i == column ? 1 : 0) - seen[i * 3 + column]),
              ].reduce((a, b) => a + b),
        0.0,
        0.0,
      ],
      0, 0, 0, 1, 0, //
    ];
  }

  static List<double> _matrixForFilter(PdfReadingFilter mode) => switch (mode) {
    PdfReadingFilter.cream ||
    PdfReadingFilter.sepia ||
    PdfReadingFilter.softGray ||
    PdfReadingFilter.green ||
    PdfReadingFilter.blue ||
    PdfReadingFilter.rose => _tint(mode._paper, mode._ink),
    PdfReadingFilter.black ||
    PdfReadingFilter.midnight ||
    PdfReadingFilter.forest => _night(mode._paper, mode._ink),
    PdfReadingFilter.amber ||
    PdfReadingFilter.red => _twoColors(mode._paper, mode._ink),
    PdfReadingFilter.contrast => _strong(1.5),
    PdfReadingFilter.eInk => _strong(1.3, gray: true),
    PdfReadingFilter.normal => const <double>[
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ],
    PdfReadingFilter.inverted => const <double>[
      -1,
      0,
      0,
      0,
      255,
      0,
      -1,
      0,
      0,
      255,
      0,
      0,
      -1,
      0,
      255,
      0,
      0,
      0,
      1,
      0,
    ],
    // Hue-preserving dark reading matrix: inverts luminance to comfortable
    // obsidian charcoal (#16181F) while rotating hue by 180 deg so blue/red/
    // green highlights and diagrams remain recognizable.
    PdfReadingFilter.smartDark => const <double>[
      -0.62,
      -0.58,
      -0.58,
      0,
      232,
      -0.58,
      -0.62,
      -0.58,
      0,
      234,
      -0.58,
      -0.58,
      -0.62,
      0,
      240,
      0,
      0,
      0,
      1,
      0,
    ].let(_smartDarkMatrix),
    PdfReadingFilter.warm => const <double>[
      1.0,
      0.0,
      0.0,
      0,
      8,
      0.0,
      0.94,
      0.0,
      0,
      2,
      0.0,
      0.0,
      0.80,
      0,
      -6,
      0,
      0,
      0,
      1,
      0,
    ],
    PdfReadingFilter.grayscale => const <double>[
      0.2126,
      0.7152,
      0.0722,
      0,
      0,
      0.2126,
      0.7152,
      0.0722,
      0,
      0,
      0.2126,
      0.7152,
      0.0722,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ],
  };

  static List<double> _between(
    int paper,
    int ink,
    double Function(int row, int column) part,
  ) {
    double channel(int color, int row) =>
        (color >> (16 - 8 * row) & 0xFF).toDouble();
    return [
      for (var row = 0; row < 3; row++) ...[
        for (var column = 0; column < 3; column++)
          (channel(paper, row) - channel(ink, row)) / 255 * part(row, column),
        0.0,
        channel(ink, row),
      ],
      0, 0, 0, 1, 0, //
    ];
  }

  /// White becomes the paper and black the ink. Colors stay.
  static List<double> _tint(int paper, int ink) =>
      _between(paper, ink, (row, column) => row == column ? 1 : 0);

  /// The same for a dark paper. Colors keep their hue, which turning them around alone would change.
  static List<double> _night(int paper, int ink) =>
      _between(paper, ink, (row, column) => 2 / 3 - (row == column ? 1 : 0));

  /// Only the paper, the ink and what is between them.
  static List<double> _twoColors(int paper, int ink) =>
      _between(paper, ink, (_, column) => _seen[column]);

  /// How bright red, green and blue look.
  static const _seen = [0.2126, 0.7152, 0.0722];

  /// [strength] times the contrast, usually around white so that thin letters get darker.
  static List<double> _strong(
    double strength, {
    bool gray = false,
    double around = 255,
  }) => [
    for (var row = 0; row < 3; row++) ...[
      for (var column = 0; column < 3; column++)
        strength * (gray ? _seen[column] : (row == column ? 1 : 0)),
      0.0,
      around * (1 - strength),
    ],
    0, 0, 0, 1, 0, //
  ];

  /// Computes a gentle invert + 180 deg hue-rotation matrix so white pages
  /// become soft dark slate while chromatic inks keep their natural hue.
  static List<double> _smartDarkMatrix(List<double> _) {
    // Invert RGB scaled to 0.88 contrast + 180 deg hue rotation (R'=-0.33R+0.67G+0.67B etc.)
    // Combined M = HueRotate(180) * SoftInvert:
    // White (255,255,255) -> ~(22,24,28); Black (0,0,0) -> ~(228,230,235).
    return const <double>[
      0.26,
      -0.57,
      -0.57,
      0,
      230,
      -0.57,
      0.26,
      -0.57,
      0,
      232,
      -0.57,
      -0.57,
      0.26,
      0,
      238,
      0,
      0,
      0,
      1,
      0,
    ];
  }

  static List<double> _scaleBrightness(List<double> m, double b) => <double>[
    m[0] * b,
    m[1] * b,
    m[2] * b,
    m[3] * b,
    m[4] * b,
    m[5] * b,
    m[6] * b,
    m[7] * b,
    m[8] * b,
    m[9] * b,
    m[10] * b,
    m[11] * b,
    m[12] * b,
    m[13] * b,
    m[14] * b,
    m[15],
    m[16],
    m[17],
    m[18],
    m[19],
  ];
}

extension _LetExt<T> on T {
  R let<R>(R Function(T) block) => block(this);
}

/// Draws its child through [filter]. The child stays as it is when the filter changes, so no page
/// is drawn again.
class FilterLayer extends SingleChildRenderObjectWidget {
  const FilterLayer({super.key, this.filter, super.child});

  final ColorFilter? filter;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFilterLayer(filter);

  @override
  void updateRenderObject(
    BuildContext context,
    // ignore: library_private_types_in_public_api
    _RenderFilterLayer renderObject,
  ) => renderObject.filter = filter;
}

class _RenderFilterLayer extends RenderProxyBox {
  _RenderFilterLayer(this._filter);

  ColorFilter? _filter;
  set filter(ColorFilter? value) {
    if (value == _filter) return;
    final changes = (value == null) != (_filter == null);
    _filter = value;
    if (changes) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null && _filter != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final filter = _filter;
    if (filter == null) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    layer = context.pushColorFilter(
      offset,
      filter,
      super.paint,
      oldLayer: layer as ColorFilterLayer?,
    );
  }
}

/// A [FilterLayer] for [settings] that goes softly from one mode to the next, and makes letters
/// thicker when that is chosen.
class ReadingFilter extends StatefulWidget {
  const ReadingFilter({super.key, required this.settings, required this.child});

  final ReadingFilterSettings settings;
  final Widget? child;

  @override
  State<ReadingFilter> createState() => _ReadingFilterState();
}

class _ReadingFilterState extends State<ReadingFilter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _way = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
    value: 1,
  );
  late List<double>? _to = _wanted;
  List<double>? _from;

  List<double>? get _wanted =>
      widget.settings.colorMatrix(help: Look.colorHelp.value);

  void _follow() {
    final next = _wanted;
    if (listEquals(next, _to)) return;
    final now = _now;
    _to = next;
    if (!Look.softModes.value || MediaQuery.disableAnimationsOf(context)) {
      _way.value = 1;
      return;
    }
    _from = now;
    _way.forward(from: 0);
  }

  List<double>? get _now {
    if (_way.value >= 1) return _to;
    const plain = ReadingFilterSettings.identity;
    return ReadingFilterSettings.between(
      _from ?? plain,
      _to ?? plain,
      Curves.easeInOut.transform(_way.value),
    );
  }

  @override
  void dispose() {
    _way.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Preferences.instance,
    builder: (context, child) {
      _follow();
      final thicker = Look.boldLetters.value;
      return AnimatedBuilder(
        animation: _way,
        builder: (context, child) => FilterLayer(
          filter: switch (_now) {
            final matrix? => ColorFilter.matrix(matrix),
            null => null,
          },
          child: child,
        ),
        // Dark lines grow into the light around them.
        child: ImageFiltered(
          enabled: thicker > .01,
          imageFilter: ui.ImageFilter.erode(radiusX: thicker, radiusY: thicker),
          child: child,
        ),
      );
    },
    child: widget.child,
  );
}
