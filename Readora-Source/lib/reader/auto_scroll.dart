import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:pdfrx/pdfrx.dart';

import '../ui/liquid_glass.dart';
import '../ui/language.dart';

/// Scrolls the PDF by itself and lets the reader pause it and change its speed.
class AutoScrollBar extends StatefulWidget {
  const AutoScrollBar({
    super.key,
    required this.controller,
    required this.speed,
    required this.onSpeed,
    required this.onClose,
  });

  static const double minSpeed = 10, maxSpeed = 250, defaultSpeed = 40;

  final PdfViewerController controller;

  /// Pixels of the screen for each second.
  final double speed;
  final ValueChanged<double> onSpeed;
  final VoidCallback onClose;

  @override
  State<AutoScrollBar> createState() => _AutoScrollBarState();
}

class _AutoScrollBarState extends State<AutoScrollBar>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_scroll)..start();
  Duration _last = Duration.zero;
  Duration _stuck = Duration.zero;
  bool _paused = false;

  /// The way that is too short to show yet.
  double _rest = 0;

  void _scroll(Duration now) {
    final passed = now - _last;
    _last = now;
    if (_paused || !widget.controller.isReady) return;
    final seconds = (passed.inMicroseconds / 1e6).clamp(0.0, .1);
    // A move of less than a pixel of the screen would draw everything again for nothing.
    final pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    _rest += widget.speed * seconds;
    if (_rest < pixel) return;
    final step = (_rest / pixel).floorToDouble() * pixel;
    _rest -= step;
    final before = widget.controller.value;
    final top = before.storage[13];
    widget.controller.value = before.clone()..storage[13] = top - step;
    // At the end of the document nothing moves any more.
    if ((widget.controller.value.storage[13] - top).abs() > .001) {
      _stuck = Duration.zero;
    } else {
      _stuck += passed;
      if (_stuck > const Duration(seconds: 1)) _setPaused(true);
    }
  }

  void _setPaused(bool paused) {
    _stuck = Duration.zero;
    setState(() => _paused = paused);
  }

  void _change(double factor) => widget.onSpeed(
    (widget.speed * factor).clamp(
      AutoScrollBar.minSpeed,
      AutoScrollBar.maxSpeed,
    ),
  );

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GlassSurface(
    tier: GlassTier.clear,
    borderRadius: 20,
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassIconButton(
          icon: Icons.remove,
          tooltip: 'Slower',
          size: 36,
          onPressed: () => _change(1 / 1.25),
        ),
        SizedBox(
          width: 44,
          child: Text(
            '${(widget.speed / AutoScrollBar.defaultSpeed * 100).round()}%',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        GlassIconButton(
          icon: Icons.add,
          tooltip: 'Faster',
          size: 36,
          onPressed: () => _change(1.25),
        ),
        GlassIconButton(
          icon: _paused ? Icons.play_arrow : Icons.pause,
          tooltip: _paused ? 'Continue' : 'Pause',
          size: 36,
          onPressed: () => _setPaused(!_paused),
        ),
        GlassIconButton(
          icon: Icons.close,
          tooltip: 'Stop auto-scroll',
          size: 36,
          onPressed: widget.onClose,
        ),
      ],
    ),
  );
}
