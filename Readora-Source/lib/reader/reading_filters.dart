import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../ui/liquid_glass.dart';
import '../ui/language.dart';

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

/// Persistent PDF brightness and reading filter preferences.
class ReadingFilterSettings {
  const ReadingFilterSettings({
    this.brightness = defaultBrightness,
    this.filter = PdfReadingFilter.normal,
  });

  static const double minBrightness = 0.45;
  static const double maxBrightness = 1.35;
  static const double defaultBrightness = 1.0;

  final double brightness;
  final PdfReadingFilter filter;

  bool get isDefault =>
      (brightness - defaultBrightness).abs() < 0.005 &&
      filter == PdfReadingFilter.normal;

  ReadingFilterSettings copyWith({
    double? brightness,
    PdfReadingFilter? filter,
  }) => ReadingFilterSettings(
    brightness: (brightness ?? this.brightness).clamp(
      minBrightness,
      maxBrightness,
    ),
    filter: filter ?? this.filter,
  );

  /// Builds a combined 5x4 color matrix for [ColorFiltered], returning `null`
  /// when no transformation is needed (zero GPU overhead in default mode).
  ColorFilter? buildColorFilter() => switch (colorMatrix()) {
    final matrix? => ColorFilter.matrix(matrix),
    null => null,
  };

  List<double>? colorMatrix() {
    if (isDefault) return null;
    final base = _matrixForFilter(filter);
    final b = brightness.clamp(minBrightness, maxBrightness);
    if ((b - 1.0).abs() < 0.005) {
      return base;
    }
    return _scaleBrightness(base, b);
  }

  static List<double> _matrixForFilter(PdfReadingFilter mode) => switch (mode) {
    PdfReadingFilter.cream ||
    PdfReadingFilter.sepia ||
    PdfReadingFilter.softGray ||
    PdfReadingFilter.green ||
    PdfReadingFilter.blue ||
    PdfReadingFilter.rose => _tint(mode),
    PdfReadingFilter.black ||
    PdfReadingFilter.midnight ||
    PdfReadingFilter.forest => _night(mode),
    PdfReadingFilter.amber || PdfReadingFilter.red => _twoColors(mode),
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
    PdfReadingFilter mode,
    double Function(int row, int column) part,
  ) {
    double channel(int color, int row) =>
        (color >> (16 - 8 * row) & 0xFF).toDouble();
    return [
      for (var row = 0; row < 3; row++) ...[
        for (var column = 0; column < 3; column++)
          (channel(mode._paper, row) - channel(mode._ink, row)) /
              255 *
              part(row, column),
        0.0,
        channel(mode._ink, row),
      ],
      0, 0, 0, 1, 0, //
    ];
  }

  /// White becomes the paper and black the ink. Colors stay.
  static List<double> _tint(PdfReadingFilter mode) =>
      _between(mode, (row, column) => row == column ? 1 : 0);

  /// The same for a dark paper. Colors keep their hue, which turning them around alone would change.
  static List<double> _night(PdfReadingFilter mode) =>
      _between(mode, (row, column) => 2 / 3 - (row == column ? 1 : 0));

  /// Only the paper, the ink and what is between them.
  static List<double> _twoColors(PdfReadingFilter mode) =>
      _between(mode, (_, column) => _seen[column]);

  /// How bright red, green and blue look.
  static const _seen = [0.2126, 0.7152, 0.0722];

  /// [strength] times the contrast, around a light gray so that thin letters get darker.
  static List<double> _strong(double strength, {bool gray = false}) => [
    for (var row = 0; row < 3; row++) ...[
      for (var column = 0; column < 3; column++)
        strength * (gray ? _seen[column] : (row == column ? 1 : 0)),
      0.0,
      255 * (1 - strength),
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

/// Compact Liquid Glass dialog/popover for adjusting PDF brightness & reading
/// filters without affecting the rest of the application UI.
class ReadingFilterDialog extends StatelessWidget {
  const ReadingFilterDialog({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  final ReadingFilterSettings settings;
  final ValueChanged<ReadingFilterSettings> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pct = (settings.brightness * 100).round();

    return GlassDialog(
      title: Row(
        children: [
          Icon(Icons.tune_rounded, size: 20, color: scheme.primary),
          const SizedBox(width: 8),
          const Expanded(child: Text('Reading Display & Filters')),
          if (!settings.isDefault)
            TextButton(
              onPressed: () => onChanged(const ReadingFilterSettings()),
              child: const Text('Reset'),
            ),
        ],
      ),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 420,
          maxHeight: MediaQuery.sizeOf(context).height * .6,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    'PDF Brightness',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$pct%',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  GlassIconButton(
                    icon: Icons.brightness_low,
                    tooltip: 'Decrease brightness',
                    size: 32,
                    iconSize: 18,
                    onPressed:
                        settings.brightness >
                            ReadingFilterSettings.minBrightness + 0.01
                        ? () => onChanged(
                            settings.copyWith(
                              brightness: settings.brightness - 0.1,
                            ),
                          )
                        : null,
                  ),
                  Expanded(
                    child: Slider(
                      value: settings.brightness,
                      min: ReadingFilterSettings.minBrightness,
                      max: ReadingFilterSettings.maxBrightness,
                      divisions: 18,
                      label: tr('$pct%'),
                      onChanged: (v) =>
                          onChanged(settings.copyWith(brightness: v)),
                    ),
                  ),
                  GlassIconButton(
                    icon: Icons.brightness_high,
                    tooltip: 'Increase brightness',
                    size: 32,
                    iconSize: 18,
                    onPressed:
                        settings.brightness <
                            ReadingFilterSettings.maxBrightness - 0.01
                        ? () => onChanged(
                            settings.copyWith(
                              brightness: settings.brightness + 0.1,
                            ),
                          )
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'PDF Reading Mode',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              for (final dark in const [false, true]) ...[
                const SizedBox(height: 8),
                Text(
                  dark ? 'For the night' : 'For the day',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in PdfReadingFilter.values)
                      if (mode.dark == dark)
                        ChoiceChip(
                          avatar: Icon(mode.icon, size: 16),
                          label: Text(mode.label),
                          selected: settings.filter == mode,
                          onSelected: (_) =>
                              onChanged(settings.copyWith(filter: mode)),
                        ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Filters adjust only the PDF viewport. Toolbars, bookmarks, and saved PDF files remain unchanged.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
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
