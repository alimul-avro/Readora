import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/look.dart';
import '../core/preferences.dart';
import '../ui/language.dart';
import '../ui/liquid_glass.dart';
import 'reading_filters.dart';

/// The brightness of the pages and the reading modes, with a small picture of the page in each.
class ReadingFilterDialog extends StatelessWidget {
  const ReadingFilterDialog({
    super.key,
    required this.settings,
    required this.onChanged,
    this.preview,
    this.onFolder,
    this.folderHasMode = false,
    this.onMore,
  });

  final ReadingFilterSettings settings;
  final ValueChanged<ReadingFilterSettings> onChanged;
  final ui.Image? preview;

  /// Uses the mode for the folder of this PDF, or stops that.
  final VoidCallback? onFolder;
  final bool folderHasMode;

  /// Opens what belongs to it in the settings, such as the night mode.
  final VoidCallback? onMore;

  static List<(String, ReadingFilterSettings)> get saved => [
    for (final item in Look.savedModes.value)
      if (item case [final String name, final String code])
        if (ReadingFilterSettings.fromCode(code) case final settings?)
          (name, settings),
  ];

  static void _keep(List<(String, ReadingFilterSettings)> modes) =>
      Look.savedModes.value = [
        for (final (name, settings) in modes) [name, settings.code],
      ];

  Future<void> _ownColors(BuildContext context) async {
    final start = settings.own ?? (paper: 0xF5EBD7, ink: 0x2B2118);
    final paper = await pickColor(context, 'Color of the paper', start.paper);
    if (paper == null || !context.mounted) return;
    final ink = await pickColor(
      context,
      'Color of the letters',
      start.ink,
      paper: paper,
    );
    if (ink == null) return;
    onChanged(settings.copyWith(own: (paper: paper, ink: ink), strength: 1));
  }

  Future<void> _save(BuildContext context) async {
    final name = await askText(context, 'Name of the mode', '');
    if (name == null || name.trim().isEmpty) return;
    _keep([
      for (final mode in saved)
        if (mode.$1 != name.trim()) mode,
      (name.trim(), settings),
    ]);
  }

  Future<void> _enter(BuildContext context) async {
    final code = await askText(context, 'Code of a mode', '');
    if (code == null || code.trim().isEmpty || !context.mounted) return;
    final found = ReadingFilterSettings.fromCode(code);
    if (found != null) {
      onChanged(found);
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => GlassDialog(
        content: const Text('This code is not complete.'),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Preferences.instance,
    builder: (context, _) => _dialog(context),
  );

  Widget _dialog(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final starred = Look.starred.value;
    final heading = TextStyle(fontSize: 12, color: scheme.onSurfaceVariant);
    Widget slider(
      String label,
      double value,
      double least,
      double most,
      ReadingFilterSettings Function(double value) change,
    ) => Row(
      children: [
        SizedBox(
          width: 118,
          child: Text(label, style: const TextStyle(fontSize: 12.5)),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(least, most),
            min: least,
            max: most,
            label: tr(label),
            onChanged: (value) => onChanged(change(value)),
          ),
        ),
      ],
    );
    Widget modes(String title, List<Widget> tiles) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Text(title, style: heading),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: tiles),
      ],
    );
    Widget tile(PdfReadingFilter mode) => _ModeTile(
      label: mode.label,
      icon: mode.icon,
      look: ReadingFilterSettings(filter: mode),
      preview: preview,
      chosen: settings.own == null && settings.filter == mode,
      starred: starred.contains(mode.name),
      onTap: () => onChanged(settings.copyWith(filter: mode)),
      onStar: () => Look.starred.value = starred.contains(mode.name)
          ? [...starred.where((name) => name != mode.name)]
          : [...starred, mode.name],
    );
    return GlassDialog(
      maxWidth: 480,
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
          maxHeight: MediaQuery.sizeOf(context).height * .66,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                slider(
                  'PDF Brightness',
                  settings.brightness,
                  ReadingFilterSettings.minBrightness,
                  ReadingFilterSettings.maxBrightness,
                  (v) => settings.copyWith(brightness: v),
                ),
                slider(
                  'Contrast',
                  settings.contrast,
                  ReadingFilterSettings.minContrast,
                  ReadingFilterSettings.maxContrast,
                  (v) => settings.copyWith(contrast: v),
                ),
                slider(
                  'Cool or warm',
                  settings.warmth,
                  -1,
                  1,
                  (v) => settings.copyWith(warmth: v.abs() < .04 ? 0 : v),
                ),
                slider(
                  'Less blue light',
                  settings.lessBlue,
                  0,
                  1,
                  (v) => settings.copyWith(lessBlue: v),
                ),
                if (settings.own != null ||
                    settings.filter != PdfReadingFilter.normal)
                  slider(
                    'Strength of the mode',
                    settings.strength,
                    .1,
                    1,
                    (v) => settings.copyWith(strength: v),
                  ),
                if (starred.isNotEmpty)
                  modes('Favorites', [
                    for (final mode in PdfReadingFilter.values)
                      if (starred.contains(mode.name)) tile(mode),
                  ]),
                if (saved.isNotEmpty || settings.own != null)
                  modes('Your own', [
                    if (settings.own != null &&
                        !saved.any((mode) => mode.$2.code == settings.code))
                      _ModeTile(
                        label: 'New',
                        icon: Icons.palette_outlined,
                        look: settings,
                        preview: preview,
                        chosen: true,
                        onTap: () {},
                      ),
                    for (final (name, look) in saved)
                      _ModeTile(
                        label: name,
                        own: true,
                        icon: Icons.palette_outlined,
                        look: look,
                        preview: preview,
                        chosen: look.code == settings.code,
                        onTap: () => onChanged(look),
                        onRemove: () => _keep([
                          for (final mode in saved)
                            if (mode.$1 != name) mode,
                        ]),
                      ),
                  ]),
                for (final dark in const [false, true])
                  modes(dark ? 'For the night' : 'For the day', [
                    for (final mode in PdfReadingFilter.values)
                      if (mode.dark == dark && !starred.contains(mode.name))
                        tile(mode),
                  ]),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final (label, action) in [
                      ('Make one from two colors…', () => _ownColors(context)),
                      if (!settings.isDefault)
                        ('Save this mode…', () => _save(context)),
                      (
                        'Copy its code',
                        () => Clipboard.setData(
                          ClipboardData(text: settings.code),
                        ),
                      ),
                      ('Enter a code…', () => _enter(context)),
                      if (onFolder != null)
                        (
                          folderHasMode
                              ? 'No own mode for this folder'
                              : 'Use for all PDFs in this folder',
                          onFolder!,
                        ),
                      if (onMore != null) ('Night mode by itself…', onMore!),
                    ])
                      ActionChip(
                        label: Text(
                          label,
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: action,
                      ),
                  ],
                ),
                _Switch(
                  'Black letters without color noise',
                  settings.clean,
                  (on) => onChanged(settings.copyWith(clean: on)),
                ),
                _Switch(
                  'Pictures keep their colors in dark modes',
                  Look.keepPictures.value,
                  (on) => Look.keepPictures.value = on,
                ),
                _Switch(
                  'Leave pages alone that are dark already',
                  Look.keepDarkPages.value,
                  (on) => Look.keepDarkPages.value = on,
                ),
                const SizedBox(height: 8),
                Text(
                  'Filters adjust only the PDF viewport. Toolbars, bookmarks, and saved PDF files remain unchanged.',
                  style: heading,
                ),
              ],
            ),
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

class _Switch extends StatelessWidget {
  const _Switch(this.label, this.value, this.onChanged);

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    value: value,
    onChanged: onChanged,
  );
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.label,
    required this.icon,
    required this.look,
    required this.preview,
    required this.chosen,
    required this.onTap,
    this.own = false,
    this.starred = false,
    this.onStar,
    this.onRemove,
  });

  final String label;
  final bool own;
  final IconData icon;
  final ReadingFilterSettings look;
  final ui.Image? preview;
  final bool chosen;
  final bool starred;
  final VoidCallback onTap;
  final VoidCallback? onStar;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: chosen,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        onLongPress: onStar ?? onRemove,
        child: Container(
          width: 92,
          height: 92,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: chosen ? scheme.primary : scheme.outlineVariant,
              width: chosen ? 2 : 1,
            ),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                bottom: 22,
                child: FilterLayer(
                  filter: look.buildColorFilter(),
                  child: preview == null
                      ? ColoredBox(
                          color: Colors.white,
                          child: Icon(icon, color: Colors.black),
                        )
                      : RawImage(
                          image: preview,
                          fit: BoxFit.cover,
                          alignment: Alignment.topCenter,
                        ),
                ),
              ),
              Positioned(
                left: 4,
                right: 4,
                bottom: 3,
                child: Text(
                  own ? '' : label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
              if (own)
                Positioned(
                  left: 4,
                  right: 4,
                  bottom: 3,
                  child: Text.own(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              Positioned(
                right: 2,
                top: 2,
                child: IconButton(
                  tooltip: tr(
                    onRemove != null
                        ? 'Remove'
                        : starred
                        ? 'Remove from favorites'
                        : 'Add to favorites',
                  ),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(
                    width: 26,
                    height: 26,
                  ),
                  padding: EdgeInsets.zero,
                  style: IconButton.styleFrom(
                    backgroundColor: scheme.surface.withValues(alpha: .7),
                  ),
                  iconSize: 15,
                  icon: Icon(
                    onRemove != null
                        ? Icons.close
                        : starred
                        ? Icons.star
                        : Icons.star_border,
                  ),
                  onPressed: onRemove ?? onStar,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for one line of text.
Future<String?> askText(BuildContext context, String title, String text) {
  final input = TextEditingController(text: text);
  return showDialog<String>(
    context: context,
    builder: (context) => GlassDialog(
      title: Text(title),
      content: TextField(
        controller: input,
        autofocus: true,
        onSubmitted: (text) => Navigator.pop(context, text),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, input.text),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// Lets the person mix a color. With [paper], it is shown as letters on that.
Future<int?> pickColor(
  BuildContext context,
  String title,
  int start, {
  int? paper,
}) {
  var color = HSVColor.fromColor(Color(0xFF000000 | start));
  return showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        Widget slider(
          String label,
          double value,
          double most,
          HSVColor Function(double value) change,
        ) => Row(
          children: [
            SizedBox(width: 84, child: Text(label)),
            Expanded(
              child: Slider(
                value: value,
                max: most,
                label: tr(label),
                onChanged: (value) => setState(() => color = change(value)),
              ),
            ),
          ],
        );
        final mixed = color.toColor();
        return GlassDialog(
          title: Text(title),
          content: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 64,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: paper == null ? mixed : Color(0xFF000000 | paper),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'This is how it looks',
                    style: TextStyle(
                      fontSize: 16,
                      color: paper != null
                          ? mixed
                          : mixed.computeLuminance() > .4
                          ? Colors.black
                          : Colors.white,
                    ),
                  ),
                ),
                slider('Color', color.hue, 360, color.withHue),
                slider('Strength', color.saturation, 1, color.withSaturation),
                slider('Lightness', color.value, 1, color.withValue),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, mixed.toARGB32() & 0xFFFFFF),
              child: const Text('OK'),
            ),
          ],
        );
      },
    ),
  );
}
