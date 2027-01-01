import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../ui/liquid_glass.dart';
import 'reader_shortcuts.dart';
import '../ui/language.dart';

/// Lists all shortcuts. A tap on one changes it. [onChanged] is called after each change.
Future<void> showShortcutSettings(
  BuildContext context, {
  required VoidCallback onChanged,
  Future<void> Function()? onExport,
  Future<bool> Function()? onImport,
}) => showDialog<void>(
  context: context,
  builder: (context) => StatefulBuilder(
    builder: (context, setDialogState) {
      final scheme = Theme.of(context).colorScheme;
      void changed() {
        onChanged();
        setDialogState(() {});
      }

      return GlassDialog(
        title: const Text('Keyboard shortcuts'),
        content: SizedBox(
          width: 440,
          height: MediaQuery.sizeOf(context).height * .6,
          child: Material(
            type: MaterialType.transparency,
            child: ListView(
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(6, 0, 6, 6),
                  child: Text(
                    'Choose one to change its keys.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                for (final group in ShortcutGroup.values) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 10, 6, 2),
                    child: Text(
                      group.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                  for (final action in ReaderShortcutAction.values)
                    if (action.group == group)
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        title: Text(action.label),
                        trailing: Text(
                          switch (ReaderShortcuts.keysFor(action)) {
                            [] => 'None',
                            final keys => {
                              for (final key in keys) key.label,
                            }.join('  '),
                          },
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: ReaderShortcuts.isChanged(action)
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                        onTap: () async {
                          if (await _change(context, action) &&
                              context.mounted) {
                            changed();
                          }
                        },
                      ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (onExport != null)
            GlassIconButton(
              icon: Icons.file_upload_outlined,
              tooltip: 'Export the shortcuts…',
              onPressed: onExport,
            ),
          if (onImport != null)
            GlassIconButton(
              icon: Icons.file_download_outlined,
              tooltip: 'Import shortcuts…',
              onPressed: () async {
                if (await onImport() && context.mounted) changed();
              },
            ),
          TextButton(
            onPressed: ReaderShortcuts.anyChanged
                ? () {
                    ReaderShortcuts.resetAll();
                    changed();
                  }
                : null,
            child: const Text('Reset all'),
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

/// Asks for the new keys of [action]. Returns whether it changed.
Future<bool> _change(BuildContext context, ReaderShortcutAction action) async {
  KeyCombo? keys;
  final done = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) {
        final problem = keys?.problem;
        final other = keys == null ? null : ReaderShortcuts.actionFor(keys!);
        final current = ReaderShortcuts.hintFor(action);
        return Focus(
          autofocus: true,
          onKeyEvent: (node, event) {
            final key = event.logicalKey;
            // Once keys are chosen, Tab and Enter reach the buttons.
            if (key == LogicalKeyboardKey.escape ||
                event is! KeyDownEvent ||
                KeyCombo.isModifier(key)) {
              return KeyEventResult.ignored;
            }
            final pressed = KeyCombo.pressed(key);
            if (pressed.problem != null &&
                (key == LogicalKeyboardKey.tab ||
                    key == LogicalKeyboardKey.enter)) {
              return KeyEventResult.ignored;
            }
            if (pressed.key == LogicalKeyboardKey.space &&
                !node.hasPrimaryFocus) {
              return KeyEventResult.ignored;
            }
            setDialogState(() => keys = pressed);
            return KeyEventResult.handled;
          },
          child: GlassDialog(
            title: Text(action.label),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Press the new keys.'),
                const SizedBox(height: 14),
                Text(
                  keys?.label ?? (current.isEmpty ? 'None' : current),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  problem ??
                      (other != null && other != action
                          ? 'Now used for "${other.label}", which loses it.'
                          : ''),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  ReaderShortcuts.assign(action, null);
                  Navigator.pop(context, true);
                },
                child: const Text('No keys'),
              ),
              if (ReaderShortcuts.isChanged(action))
                TextButton(
                  onPressed: () {
                    ReaderShortcuts.reset(action);
                    Navigator.pop(context, true);
                  },
                  child: const Text('Default'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: keys == null || problem != null
                    ? null
                    : () {
                        ReaderShortcuts.assign(action, keys);
                        Navigator.pop(context, true);
                      },
                child: const Text('Use'),
              ),
            ],
          ),
        );
      },
    ),
  );
  return done ?? false;
}
