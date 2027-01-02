import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/look.dart';
import '../core/preferences.dart';
import '../platform/screen_light.dart';
import '../ui/language.dart';
import '../ui/liquid_glass.dart';

/// Lies over the whole app: extra darkness, reminders, the lock against touches, and the smaller
/// app for one hand.
class ComfortLayer extends StatefulWidget {
  const ComfortLayer({super.key, required this.child});

  final Widget child;

  /// Whether touches do nothing now.
  static final ValueNotifier<bool> locked = ValueNotifier(false);

  /// Whether everything is moved down to the thumb.
  static final ValueNotifier<bool> oneHanded = ValueNotifier(false);

  @override
  State<ComfortLayer> createState() => _ComfortLayerState();
}

class _ComfortLayerState extends State<ComfortLayer> {
  final _rested = ValueNotifier(false);
  final _reminder = ValueNotifier<String?>(null);
  final _sinceTouch = Stopwatch()..start();
  final _sinceBlink = Stopwatch()..start();
  final _sinceDistance = Stopwatch()..start();
  Timer? _clock;
  Timer? _reminderEnd;

  Preferences get _prefs => Preferences.instance;

  @override
  void initState() {
    super.initState();
    _prefs.addListener(_plan);
    HardwareKeyboard.instance.addHandler(_onKey);
    _plan();
  }

  @override
  void dispose() {
    _prefs.removeListener(_plan);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _clock?.cancel();
    _reminderEnd?.cancel();
    _rested.dispose();
    _reminder.dispose();
    super.dispose();
  }

  /// The clock runs only when something needs it.
  void _plan() {
    final needed =
        Look.idleDim.value > 0 ||
        Look.blink.value > 0 ||
        Look.distance.value > 0;
    if (!needed) {
      _clock?.cancel();
      _clock = null;
      _rested.value = false;
      return;
    }
    _clock ??= Timer.periodic(const Duration(seconds: 5), (_) => _look());
  }

  void _look() {
    final idle = Look.idleDim.value;
    _rested.value = idle > 0 && _sinceTouch.elapsed >= Duration(minutes: idle);
    if (_rested.value) return;
    _remind(Look.blink.value, _sinceBlink, 'Blink a few times.');
    _remind(
      Look.distance.value,
      _sinceDistance,
      'Look into the distance, and hold the page an arm away.',
    );
  }

  void _remind(int minutes, Stopwatch since, String text) {
    if (minutes <= 0) {
      since.reset();
      return;
    }
    if (since.elapsed < Duration(minutes: minutes)) return;
    since.reset();
    _reminder.value = text;
    _reminderEnd?.cancel();
    _reminderEnd = Timer(const Duration(seconds: 6), () {
      if (mounted) _reminder.value = null;
    });
  }

  bool _onKey(KeyEvent event) {
    _touched();
    // Nobody can be left without a way out.
    if (ComfortLayer.locked.value &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      ComfortLayer.locked.value = false;
      return true;
    }
    return false;
  }

  void _touched([Object? _]) {
    _sinceTouch.reset();
    _rested.value = false;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _touched,
    onPointerHover: _touched,
    onPointerSignal: _touched,
    child: Stack(
      // Without this it would be as small as the empty boxes in it, and nothing could be seen.
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        ValueListenableBuilder(
          valueListenable: ComfortLayer.oneHanded,
          builder: (context, oneHanded, child) => Positioned.fill(
            top: oneHanded ? MediaQuery.sizeOf(context).height * .36 : 0,
            child: child!,
          ),
          child: widget.child,
        ),
        ValueListenableBuilder(
          valueListenable: ComfortLayer.oneHanded,
          builder: (context, oneHanded, _) => oneHanded
              ? Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: MediaQuery.sizeOf(context).height * .36,
                  child: GestureDetector(
                    onTap: () => ComfortLayer.oneHanded.value = false,
                    child: const ColoredBox(
                      color: Colors.black,
                      child: Center(
                        child: Icon(
                          Icons.keyboard_arrow_up,
                          color: Colors.white54,
                          size: 36,
                        ),
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        ValueListenableBuilder(
          valueListenable: ComfortLayer.locked,
          builder: (context, locked, _) => locked
              ? const Positioned.fill(child: _TouchLock())
              : const SizedBox.shrink(),
        ),
        Positioned(
          left: 24,
          right: 24,
          bottom: 120,
          child: IgnorePointer(
            child: ValueListenableBuilder(
              valueListenable: _reminder,
              builder: (context, text, _) => text == null
                  ? const SizedBox.shrink()
                  : Center(
                      child: Material(
                        type: MaterialType.transparency,
                        child: GlassSurface(
                          tier: GlassTier.clear,
                          borderRadius: 18,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.remove_red_eye_outlined,
                                size: 18,
                              ),
                              const SizedBox(width: 10),
                              Flexible(child: Text(text)),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                _prefs,
                ScreenLight.instance,
                _rested,
              ]),
              builder: (context, _) {
                final dark = Look.overlay;
                if (_clock == null && dark < .005) {
                  return const SizedBox.shrink();
                }
                return AnimatedContainer(
                  duration: _rested.value
                      ? const Duration(seconds: 20)
                      : const Duration(milliseconds: 250),
                  color: Colors.black.withValues(
                    alpha: _rested.value ? math.max(.7, dark) : dark,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    ),
  );
}

/// Takes all touches until the button is held for a moment.
class _TouchLock extends StatelessWidget {
  const _TouchLock();

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () {},
    onPanStart: (_) {},
    child: Align(
      alignment: const Alignment(0, .86),
      child: Semantics(
        button: true,
        label: tr('Hold to unlock touches'),
        child: GestureDetector(
          onLongPress: () {
            unawaited(HapticFeedback.mediumImpact());
            ComfortLayer.locked.value = false;
          },
          child: Material(
            type: MaterialType.transparency,
            child: GlassSurface(
              tier: GlassTier.clear,
              borderRadius: 22,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline, size: 18),
                  SizedBox(width: 8),
                  Text('Hold to unlock touches'),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
