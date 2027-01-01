import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../ui/liquid_glass.dart';
import 'app_lock.dart';
import '../ui/language.dart';

/// Switches the lock on, or changes it after asking for the PIN.
Future<void> showAppLockSettings(
  BuildContext context,
  AppLock lock, {
  required bool hasFingerprint,
}) async {
  if (!lock.enabled) {
    final pin = await _askNewPin(context);
    if (pin != null) await lock.setPin(pin);
    return;
  }
  if (!await _askPin(context, lock) || !context.mounted) return;
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => GlassDialog(
      title: const Text('Lock of Readora'),
      content: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasFingerprint)
              ListenableBuilder(
                listenable: lock,
                builder: (context, _) => SwitchListTile(
                  dense: true,
                  title: const Text('Unlock with fingerprint or face'),
                  value: lock.fingerprint,
                  onChanged: lock.setFingerprint,
                ),
              ),
            ListTile(
              dense: true,
              title: const Text('Change the PIN…'),
              onTap: () => Navigator.pop(context, 'change'),
            ),
            ListTile(
              dense: true,
              title: const Text('Switch the lock off'),
              onTap: () => Navigator.pop(context, 'off'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
  if (choice == 'off') await lock.remove();
  if (choice == 'change' && context.mounted) {
    final pin = await _askNewPin(context);
    if (pin != null) await lock.setPin(pin);
  }
}

TextField _pinField(
  TextEditingController field,
  String label, {
  String? error,
  bool focus = false,
  VoidCallback? onSubmitted,
}) => TextField(
  controller: field,
  autofocus: focus,
  obscureText: true,
  keyboardType: TextInputType.number,
  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
  decoration: InputDecoration(labelText: tr(label), errorText: error),
  onSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
);

Future<String?> _askNewPin(BuildContext context) async {
  final first = TextEditingController(), second = TextEditingController();
  String? error;
  final pin = await showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) {
        void submit() {
          if (first.text.length < AppLock.minLength) {
            setDialogState(
              () => error = 'Use at least ${AppLock.minLength} digits.',
            );
          } else if (first.text != second.text) {
            setDialogState(() => error = 'The two PINs are not the same.');
          } else {
            Navigator.pop(context, first.text);
          }
        }

        return GlassDialog(
          title: const Text('New PIN'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Readora asks for it when it starts and after one minute away. '
                'It keeps others out of Readora, but does not encrypt your '
                'PDFs: other programs can still open them. Nobody can tell you '
                'the PIN when you forget it.',
                style: TextStyle(fontSize: 12),
              ),
              _pinField(first, 'PIN', focus: true),
              _pinField(second, 'PIN again', error: error, onSubmitted: submit),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: submit, child: const Text('Set')),
          ],
        );
      },
    ),
  );
  _disposeLater([first, second]);
  return pin;
}

Future<bool> _askPin(BuildContext context, AppLock lock) async {
  final field = TextEditingController();
  String? error;
  var checking = false;
  final right = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) {
        Future<void> submit() async {
          if (checking) return;
          final wait = lock.wait;
          if (wait > Duration.zero) {
            setDialogState(() => error = 'Wait ${wait.inSeconds + 1} seconds.');
            return;
          }
          setDialogState(() => checking = true);
          final right = await lock.check(field.text);
          if (!context.mounted) return;
          if (right) {
            Navigator.pop(context, true);
          } else {
            field.clear();
            setDialogState(() {
              checking = false;
              error = 'This PIN is wrong.';
            });
          }
        }

        return GlassDialog(
          title: const Text('Your PIN'),
          content: _pinField(
            field,
            'PIN',
            error: error,
            focus: true,
            onSubmitted: submit,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: checking ? null : submit,
              child: const Text('Continue'),
            ),
          ],
        );
      },
    ),
  );
  _disposeLater([field]);
  return right ?? false;
}

/// A dialog still shows its fields while it fades out.
void _disposeLater(List<TextEditingController> fields) =>
    Future<void>.delayed(const Duration(seconds: 1), () {
      for (final field in fields) {
        field.dispose();
      }
    });
