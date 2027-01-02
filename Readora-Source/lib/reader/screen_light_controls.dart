import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Text;

import '../core/look.dart';
import '../core/preferences.dart';
import '../platform/screen_light.dart';
import '../ui/language.dart';
import '../ui/liquid_glass.dart';
import 'reader_shortcuts.dart';

/// Makes the screen darker or brighter, right in the toolbar.
class ScreenLightButtons extends StatefulWidget {
  const ScreenLightButtons({
    super.key,
    required this.size,
    required this.iconSize,
    required this.vertical,
    this.onOpened,
    this.onClosed,
  });

  final double size;
  final double iconSize;
  final bool vertical;
  final VoidCallback? onOpened;
  final VoidCallback? onClosed;

  @override
  State<ScreenLightButtons> createState() => _ScreenLightButtonsState();
}

class _ScreenLightButtonsState extends State<ScreenLightButtons> {
  final _light = ScreenLight.instance;

  @override
  void initState() {
    super.initState();
    if (_light.level == null) unawaited(_light.refresh());
  }

  Future<void> _open() async {
    widget.onOpened?.call();
    try {
      await showScreenLight(context);
    } finally {
      widget.onClosed?.call();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_light, Preferences.instance]),
    builder: (context, _) {
      final level = _light.level;
      final percent = level == null ? null : (level * 100).round();
      String tip(String label, ReaderShortcutAction action) =>
          ReaderShortcuts.tooltip(
            label,
            action,
            showShortcut: !Platform.isAndroid,
          );
      final buttons = [
        GlassIconButton(
          icon: Icons.brightness_low,
          tooltip: tip('Darker screen', ReaderShortcutAction.screenDarker),
          size: widget.size,
          iconSize: widget.iconSize,
          onPressed:
              (level ?? 0) <= ScreenLight.least &&
                  Look.dim.value >= Look.mostDim
              ? null
              : () => unawaited(_light.change(-ScreenLight.step)),
        ),
        GlassPageChip(
          label: percent == null
              ? '–'
              : Look.dim.value > 0
              ? '−${(Look.dim.value * 100).round()}'
              : widget.vertical
              ? '$percent'
              : '$percent%',
          tooltip: 'Brightness of the screen',
          minWidth: widget.vertical ? 36 : 48,
          onPressed: _open,
        ),
        GlassIconButton(
          icon: Icons.brightness_high,
          tooltip: tip('Brighter screen', ReaderShortcutAction.screenBrighter),
          size: widget.size,
          iconSize: widget.iconSize,
          onPressed: (level ?? 1) >= 1 && Look.dim.value <= 0
              ? null
              : () => unawaited(_light.change(ScreenLight.step)),
        ),
      ];
      return widget.vertical
          ? Column(mainAxisSize: MainAxisSize.min, children: buttons)
          : Row(mainAxisSize: MainAxisSize.min, children: buttons);
    },
  );
}

/// The brightness of the screen with a slider.
Future<void> showScreenLight(BuildContext context) {
  final light = ScreenLight.instance;
  unawaited(light.refresh());
  return showDialog<void>(
    context: context,
    // The page stays as it is, to judge the brightness by it.
    barrierColor: Colors.transparent,
    builder: (context) => ListenableBuilder(
      listenable: Listenable.merge([light, Preferences.instance]),
      builder: (context, _) {
        final level = light.level;
        return GlassDialog(
          title: const Text('Brightness of the screen'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (light.unavailable)
                const Text(
                  "This screen doesn't let apps change its brightness. Use the brightness of the page instead, under “Brightness and filters”. Some monitors have a setting called DDC/CI that allows it.",
                  style: TextStyle(fontSize: 13),
                )
              else
                Material(
                  type: MaterialType.transparency,
                  child: Row(
                    children: [
                      const Icon(Icons.brightness_low, size: 18),
                      Expanded(
                        child: Slider(
                          value: (level ?? .5).clamp(ScreenLight.least, 1),
                          min: ScreenLight.least,
                          onChanged: level == null
                              ? null
                              : (next) => unawaited(light.set(next)),
                        ),
                      ),
                      const Icon(Icons.brightness_high, size: 18),
                    ],
                  ),
                ),
              Material(
                type: MaterialType.transparency,
                child: Row(
                  children: [
                    const SizedBox(width: 96, child: Text('Even darker')),
                    Expanded(
                      child: Slider(
                        value: Look.dim.value.clamp(0, Look.mostDim),
                        max: Look.mostDim,
                        onChanged: (next) => Look.dim.value = next,
                      ),
                    ),
                  ],
                ),
              ),
              if (!light.unavailable)
                Text(
                  Platform.isAndroid
                      ? 'This counts while Readora is in front.'
                      : 'This changes the screen for all programs.',
                  style: const TextStyle(fontSize: 12),
                ),
            ],
          ),
          actions: [
            if (!light.unavailable)
              TextButton(
                onPressed: () => unawaited(light.toggleLowest()),
                child: const Text('Lowest and back'),
              ),
            if (light.own)
              TextButton(
                onPressed: () => unawaited(light.followDevice()),
                child: const Text('Like the device'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        );
      },
    ),
  );
}
