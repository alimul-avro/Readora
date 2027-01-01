import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Text;

import '../ui/brand.dart';
import 'preferences.dart';
import '../ui/language.dart';

const _tilePadding = EdgeInsets.symmetric(horizontal: 6);
const _small = TextStyle(fontSize: 11);

/// Rebuilds its part of the settings when a preference changes.
class PreferenceSection extends StatelessWidget {
  const PreferenceSection(this.build_, {super.key});

  final List<Widget> Function(BuildContext context, Preferences preferences)
  build_;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Preferences.instance,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: build_(context, Preferences.instance),
    ),
  );
}

Widget _switch(
  String title,
  String subtitle,
  bool value,
  ValueChanged<bool> onChanged,
) => SwitchListTile(
  dense: true,
  contentPadding: _tilePadding,
  title: Text(title),
  subtitle: Text(subtitle, style: _small),
  value: value,
  onChanged: onChanged,
);

/// The color theme and how it is used.
class LookSettings extends StatelessWidget {
  const LookSettings({super.key});

  @override
  Widget build(BuildContext context) => PreferenceSection((context, p) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final palette in ReadoraPalette.values)
              _Swatch(
                palette: palette,
                tone: palette.tone(dark),
                chosen: ReadoraPalette.fromName(p.palette) == palette,
                ring: scheme.onSurface,
                onTap: () => p.palette = palette.name,
              ),
          ],
        ),
      ),
      ListTile(
        dense: true,
        contentPadding: _tilePadding,
        title: const Text('Language'),
        trailing: DropdownButton<String>(
          value: const {'en', 'bn'}.contains(p.language) ? p.language : '',
          underline: const SizedBox.shrink(),
          items: const [
            DropdownMenuItem(value: '', child: Text('Like the system')),
            DropdownMenuItem(value: 'en', child: Text('English')),
            DropdownMenuItem(value: 'bn', child: Text('বাংলা')),
          ],
          onChanged: (value) => p.language = value ?? '',
        ),
      ),
      _switch(
        'True black in dark mode',
        'Uses less power on OLED screens.',
        p.black,
        (v) => p.black = v,
      ),
      _switch(
        'Strong contrast',
        'Clear lines and plain backgrounds, easier to see.',
        p.contrast,
        (v) => p.contrast = v,
      ),
      _switch(
        'Less motion',
        'No sliding or fading. Also follows the setting of your system.',
        p.calm,
        (v) => p.calm = v,
      ),
    ];
  });
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.palette,
    required this.tone,
    required this.chosen,
    required this.ring,
    required this.onTap,
  });

  final ReadoraPalette palette;
  final PaletteTone tone;
  final bool chosen;
  final Color ring;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: chosen,
    label: palette.label,
    excludeSemantics: true,
    child: Tooltip(
      message: palette.label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: tone.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: chosen ? ring : tone.border,
              width: chosen ? 2 : 1,
            ),
          ),
          child: Center(
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: tone.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Light or heavy.
class EffortSettings extends StatelessWidget {
  const EffortSettings({super.key});

  @override
  Widget build(BuildContext context) => PreferenceSection(
    (context, p) => [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
        child: SegmentedButton<Effort>(
          showSelectedIcon: false,
          segments: [
            for (final effort in Effort.values)
              ButtonSegment(value: effort, label: Text(effort.label)),
          ],
          selected: {p.effort},
          onSelectionChanged: (chosen) => p.effort = chosen.first,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
        child: Text(
          '${p.effort.description} Pages look equally sharp in both.',
          style: _small,
        ),
      ),
    ],
  );
}

/// How long automatic saving waits.
class SaveDelaySettings extends StatelessWidget {
  const SaveDelaySettings({super.key});

  static String _label(Duration delay) => delay.inMinutes >= 1
      ? '${delay.inMinutes} min'
      : '${(delay.inMilliseconds / 1000).round()} s';

  @override
  Widget build(BuildContext context) => PreferenceSection(
    (context, p) => [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Save after', style: _small),
            for (final delay in Preferences.saveDelays)
              ChoiceChip(
                label: Text(_label(delay)),
                selected: p.saveDelay == delay,
                onSelected: (_) => p.saveDelay = delay,
              ),
          ],
        ),
      ),
    ],
  );
}

class PrivacySettings extends StatelessWidget {
  const PrivacySettings({super.key});

  @override
  Widget build(BuildContext context) => PreferenceSection(
    (context, p) => [
      _switch(
        'Ask before opening links',
        'Shows the full address of a link in a PDF first.',
        p.askLinks,
        (v) => p.askLinks = v,
      ),
      _switch(
        'Hide from screenshots',
        Platform.isAndroid
            ? 'Screenshots, recordings and the list of recent apps show nothing of Readora.'
            : 'Screenshots and recordings show nothing of Readora.',
        p.hideContent,
        (v) => p.hideContent = v,
      ),
    ],
  );
}

class PanelSettings extends StatelessWidget {
  const PanelSettings({super.key});

  @override
  Widget build(BuildContext context) => PreferenceSection(
    (context, p) => [
      _switch(
        'Bookmarks beside the page',
        'On wide screens, tablets and open foldables.',
        p.panelBeside,
        (v) => p.panelBeside = v,
      ),
    ],
  );
}
