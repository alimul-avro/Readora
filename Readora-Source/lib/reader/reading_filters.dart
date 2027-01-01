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
  grayscale('Grayscale', Icons.filter_b_and_w);

  const PdfReadingFilter(this.label, this.icon);

  final String label;
  final IconData icon;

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
  ColorFilter? buildColorFilter() {
    if (isDefault) return null;
    final base = _matrixForFilter(filter);
    final b = brightness.clamp(minBrightness, maxBrightness);
    if ((b - 1.0).abs() < 0.005) {
      return ColorFilter.matrix(base);
    }
    return ColorFilter.matrix(_scaleBrightness(base, b));
  }

  static List<double> _matrixForFilter(PdfReadingFilter mode) => switch (mode) {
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
        constraints: const BoxConstraints(maxWidth: 380),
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
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final mode in PdfReadingFilter.values)
                  ChoiceChip(
                    avatar: Icon(mode.icon, size: 16),
                    label: Text(mode.label),
                    selected: settings.filter == mode,
                    onSelected: (_) =>
                        onChanged(settings.copyWith(filter: mode)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Filters adjust only the PDF viewport. Toolbars, bookmarks, and saved PDF files remain unchanged.',
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
            ),
          ],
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
