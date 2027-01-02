import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/look.dart';
import '../core/preferences.dart';
import '../ui/language.dart';
import '../ui/liquid_glass.dart';

/// What sliding can change.
enum SlideTarget {
  light('light', 'Brightness of the screen', Icons.brightness_6_outlined),
  page('page', 'Brightness of the page', Icons.brightness_high_outlined),
  warmth('warmth', 'Cool or warm', Icons.local_fire_department_outlined);

  const SlideTarget(this.name_, this.label, this.icon);

  final String name_;
  final String label;
  final IconData icon;

  static SlideTarget? of(String gesture) {
    final name = Look.gesture(gesture);
    for (final target in values) {
      if (target.name_ == name) return target;
    }
    return null;
  }
}

/// Lies over the pages and feels the gestures that the viewer doesn't have.
class ReaderGestures extends StatefulWidget {
  const ReaderGestures({
    super.key,
    required this.onSlide,
    required this.onAction,
    required this.atTop,
  });

  /// Changes something by a part of its whole way, and returns what it is now in percent.
  final int? Function(SlideTarget target, double by) onSlide;

  /// Does what was chosen for the gesture.
  final void Function(String gesture) onAction;

  /// Whether the page can't go further down.
  final bool Function() atTop;

  @override
  State<ReaderGestures> createState() => _ReaderGesturesState();
}

class _ReaderGesturesState extends State<ReaderGestures> {
  static const double _edge = 24;

  bool _wheelHeld = false;
  (SlideTarget, int)? _shown;
  Timer? _hide;
  Offset? _down;
  Duration _downAt = Duration.zero;
  int _fingers = 0;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _hide?.cancel();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    final held = keyboard.isControlPressed && keyboard.isAltPressed;
    if (held != _wheelHeld) setState(() => _wheelHeld = held);
    return false;
  }

  void _slide(SlideTarget target, double by) {
    final now = widget.onSlide(target, by);
    if (now == null || !mounted) return;
    setState(() => _shown = (target, now));
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _shown = null);
    });
  }

  double get _height => math.max(200, context.size?.height ?? 600) * .8;

  void _up(PointerUpEvent event) {
    final down = _down;
    _fingers = math.max(0, _fingers - 1);
    _down = null;
    if (down == null || event.kind == PointerDeviceKind.mouse) return;
    final way = event.position - down;
    if (way.dy > 150 &&
        way.dx.abs() < way.dy * .35 &&
        event.timeStamp - _downAt < const Duration(milliseconds: 450)) {
      widget.onAction('down');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Preferences.instance,
    builder: (context, _) {
      const touch = {PointerDeviceKind.touch, PointerDeviceKind.stylus};
      final edge = SlideTarget.of('edge');
      final two = SlideTarget.of('two');
      final left = Look.leftHanded.value;
      return Stack(
        children: [
          if (Look.gesture('down').isNotEmpty)
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (event) {
                  _fingers++;
                  _downAt = event.timeStamp;
                  _down = _fingers == 1 && widget.atTop()
                      ? event.position
                      : null;
                },
                onPointerCancel: (_) {
                  _fingers = math.max(0, _fingers - 1);
                  _down = null;
                },
                onPointerUp: _up,
              ),
            ),
          if (two != null)
            Positioned.fill(
              child: RawGestureDetector(
                behavior: HitTestBehavior.translucent,
                gestures: {
                  TwoFingerSlide:
                      GestureRecognizerFactoryWithHandlers<TwoFingerSlide>(
                        TwoFingerSlide.new,
                        (slide) =>
                            slide.onSlide = (by) => _slide(two, -by / _height),
                      ),
                },
              ),
            ),
          if (edge != null)
            Positioned(
              left: left ? null : 0,
              right: left ? 0 : null,
              top: 0,
              bottom: 0,
              width: _edge,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                supportedDevices: touch,
                onVerticalDragUpdate: (details) =>
                    _slide(edge, -details.delta.dy / _height),
              ),
            ),
          if (Look.gesture('hold').isNotEmpty)
            Positioned(
              left: left ? 0 : null,
              right: left ? null : 0,
              top: 0,
              bottom: 0,
              width: _edge,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                supportedDevices: touch,
                onLongPress: () {
                  unawaited(HapticFeedback.selectionClick());
                  widget.onAction('hold');
                },
              ),
            ),
          if (_wheelHeld)
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerSignal: (event) {
                  if (event is! PointerScrollEvent) return;
                  _slide(
                    SlideTarget.light,
                    (event.scrollDelta.dy > 0 ? -1 : 1) *
                        Look.brightStep.value /
                        200,
                  );
                },
              ),
            ),
          if (Look.bigPointer.value)
            const Positioned.fill(child: _BigPointer()),
          if (_shown case (final target, final percent))
            Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: GlassSurface(
                    tier: GlassTier.clear,
                    borderRadius: 20,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(target.icon, size: 20),
                        const SizedBox(width: 10),
                        Text(
                          '$percent%',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Two fingers that go up or down together. Zooming with two fingers stays with the viewer.
class TwoFingerSlide extends OneSequenceGestureRecognizer {
  TwoFingerSlide() : super(supportedDevices: const {PointerDeviceKind.touch});

  void Function(double by)? onSlide;

  final Map<int, Offset> _start = {};
  final Map<int, Offset> _now = {};
  bool _won = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (_now.length == 2) {
      resolve(GestureDisposition.rejected);
      return;
    }
    _start[event.pointer] = _now[event.pointer] = event.position;
    for (final pointer in _now.keys) {
      _start[pointer] = _now[pointer]!;
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent && _now.length == 2) {
      _now[event.pointer] = event.position;
      if (_won) {
        onSlide?.call(event.delta.dy / 2);
      } else {
        _decide();
      }
    }
    stopTrackingIfPointerNoLongerDown(event);
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _now.remove(event.pointer);
      _start.remove(event.pointer);
    }
  }

  void _decide() {
    final ways = [for (final p in _now.keys) _now[p]! - _start[p]!];
    final apart =
        ((_now.values.first - _now.values.last).distance -
                (_start.values.first - _start.values.last).distance)
            .abs();
    if (apart > 16 || ways.any((way) => way.dx.abs() > 16)) {
      resolve(GestureDisposition.rejected);
    } else if (ways.every((way) => way.dy > 9) ||
        ways.every((way) => way.dy < -9)) {
      _won = true;
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    if (!_won) resolve(GestureDisposition.rejected);
    _won = false;
    _now.clear();
    _start.clear();
  }

  @override
  String get debugDescription => 'two finger slide';
}

/// A pointer that is easy to find.
class _BigPointer extends StatefulWidget {
  const _BigPointer();

  @override
  State<_BigPointer> createState() => _BigPointerState();
}

class _BigPointerState extends State<_BigPointer> {
  final _at = ValueNotifier<Offset?>(null);

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerHover: (event) => _at.value = event.localPosition,
    onPointerMove: (event) => _at.value = event.localPosition,
    child: MouseRegion(
      opaque: false,
      cursor: SystemMouseCursors.none,
      onExit: (_) => _at.value = null,
      child: IgnorePointer(
        child: CustomPaint(painter: _Arrow(_at), size: Size.infinite),
      ),
    ),
  );
}

class _Arrow extends CustomPainter {
  _Arrow(this.at) : super(repaint: at);

  final ValueNotifier<Offset?> at;

  @override
  void paint(Canvas canvas, Size size) {
    final tip = at.value;
    if (tip == null) return;
    final arrow = Path()
      ..moveTo(0, 0)
      ..lineTo(0, 42)
      ..lineTo(10, 33)
      ..lineTo(17, 49)
      ..lineTo(25, 45)
      ..lineTo(18, 30)
      ..lineTo(31, 30)
      ..close();
    canvas
      ..translate(tip.dx, tip.dy)
      ..drawPath(arrow, Paint()..color = Colors.black)
      ..drawPath(
        arrow,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
  }

  @override
  bool shouldRepaint(_Arrow old) => old.at != at;
}
