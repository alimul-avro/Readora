import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:pdfrx/pdfrx.dart';

import '../ui/language.dart';

/// When the scrollbar of the pages can be seen.
enum ScrollbarShown {
  auto('Hides by itself'),
  always('Always shown'),
  never('Hidden');

  const ScrollbarShown(this.label);

  final String label;

  static ScrollbarShown fromName(String name) =>
      values.asNameMap()[name] ?? ScrollbarShown.auto;

  ScrollbarShown get next => values[(index + 1) % values.length];
}

/// Moves through all pages of a PDF. With [ScrollbarShown.auto] it comes when the pages move or the
/// pointer is near the edge, and goes again.
class PageScrollbar extends StatefulWidget {
  const PageScrollbar({
    super.key,
    required this.controller,
    required this.shown,
    required this.horizontal,
  });

  final PdfViewerController controller;
  final ScrollbarShown shown;
  final bool horizontal;

  /// How far from the edge the pointer brings it.
  static const double reach = 48;
  static const double shortest = 48;

  @override
  State<PageScrollbar> createState() => _PageScrollbarState();
}

class _PageScrollbarState extends State<PageScrollbar> {
  static const _stay = Duration(milliseconds: 1400);

  final _visible = ValueNotifier(false);
  bool _near = false;
  double? _grab;
  Timer? _hide;
  Offset? _last;

  PdfViewerController get _pages => widget.controller;
  bool get _always => widget.shown == ScrollbarShown.always;

  @override
  void initState() {
    super.initState();
    _pages.addListener(_moved);
  }

  @override
  void didUpdateWidget(PageScrollbar old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_moved);
      _pages.addListener(_moved);
    }
  }

  @override
  void dispose() {
    _pages.removeListener(_moved);
    _hide?.cancel();
    if (_grab != null) _pages.endUserScroll();
    _visible.dispose();
    super.dispose();
  }

  void _moved() {
    if (!_pages.isReady) return;
    final matrix = _pages.value;
    final now = Offset(matrix.storage[12], matrix.storage[13]);
    final before = _last;
    _last = now;
    if (before == null || before == now) return;
    _show();
  }

  void _show() {
    _visible.value = true;
    _hide?.cancel();
    if (_near || _grab != null) return;
    _hide = Timer(_stay, () => _visible.value = false);
  }

  void _setNear(bool near) {
    setState(() => _near = near);
    _show();
  }

  /// Where the part that is seen begins, how long it is, and how long all pages are together.
  (double, double, double)? _measure() {
    if (!_pages.isReady) return null;
    final seen = _pages.visibleRect, all = _pages.documentSize;
    final (start, length, total) = widget.horizontal
        ? (seen.left, seen.width, all.width)
        : (seen.top, seen.height, all.height);
    return total > length + 1 && length > 0 ? (start, length, total) : null;
  }

  void _goTo(double fraction) {
    final measured = _measure();
    if (measured == null) return;
    final (_, length, total) = measured;
    final to = fraction.clamp(0.0, 1.0) * (total - length) * _pages.currentZoom;
    final matrix = _pages.value.clone();
    matrix.storage[widget.horizontal ? 12 : 13] = -to;
    _pages.value = matrix;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.shown == ScrollbarShown.never) return const SizedBox.shrink();
    return MouseRegion(
      opaque: false,
      onEnter: (_) => _setNear(true),
      onExit: (_) => _setNear(false),
      child: LayoutBuilder(
        builder: (context, constraints) => ListenableBuilder(
          listenable: Listenable.merge([_pages, _visible]),
          builder: (context, _) => _bar(context, constraints.biggest),
        ),
      ),
    );
  }

  Widget _bar(BuildContext context, Size size) {
    final measured = _measure();
    if (measured == null) return const SizedBox.expand();
    final (start, length, total) = measured;
    final across = widget.horizontal;
    final track = across ? size.width : size.height;
    final long = math.min(
      track,
      math.max(PageScrollbar.shortest, track * length / total),
    );
    final free = math.max(1.0, track - long);
    final at = (start / (total - length)).clamp(0.0, 1.0) * free;
    final active = _near || _grab != null;
    final shown = _always || _visible.value;

    void begin(DragStartDetails details) {
      _grab =
          at - (across ? details.globalPosition.dx : details.globalPosition.dy);
      _pages.beginUserScroll();
      _show();
    }

    void update(DragUpdateDetails details) {
      final grab = _grab;
      if (grab == null) return;
      final pointer = across
          ? details.globalPosition.dx
          : details.globalPosition.dy;
      _goTo((grab + pointer) / free);
    }

    void end() {
      if (_grab == null) return;
      _grab = null;
      _pages.endUserScroll();
      _show();
    }

    final thick = active ? 11.0 : 7.0;
    final thumb = Semantics(
      label: tr('Scrollbar'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: across ? null : begin,
        onVerticalDragUpdate: across ? null : update,
        onVerticalDragEnd: across ? null : (_) => end(),
        onVerticalDragCancel: across ? null : end,
        onHorizontalDragStart: across ? begin : null,
        onHorizontalDragUpdate: across ? update : null,
        onHorizontalDragEnd: across ? (_) => end() : null,
        onHorizontalDragCancel: across ? end : null,
        child: Align(
          alignment: across ? Alignment.bottomCenter : Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: SizedBox(
              width: across ? double.infinity : thick,
              height: across ? thick : double.infinity,
              child: DecoratedBox(
                // Seen on white and on dark pages.
                decoration: BoxDecoration(
                  color: active
                      ? Theme.of(context).colorScheme.primary
                      : const Color(0xD96F7C91),
                  border: Border.all(color: const Color(0x73FFFFFF)),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return IgnorePointer(
      ignoring: !shown,
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: Stack(
          children: [
            Positioned(
              right: 0,
              bottom: across ? 0 : null,
              left: across ? at : null,
              top: across ? null : at,
              width: across ? null : 24,
              height: across ? 24 : long,
              child: across
                  ? Align(
                      alignment: Alignment.bottomLeft,
                      child: SizedBox(width: long, height: 24, child: thumb),
                    )
                  : thumb,
            ),
            if (_grab != null && _pages.pageNumber != null)
              Positioned(
                right: across ? null : 30,
                left: across ? at : null,
                top: across ? null : (at + long / 2 - 14).clamp(0.0, track),
                bottom: across ? 28 : null,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.inverseSurface,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Text.own(
                      '${_pages.pageNumber}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onInverseSurface,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
