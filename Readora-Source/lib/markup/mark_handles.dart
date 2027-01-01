import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../ui/liquid_glass.dart';
import 'text_marks.dart';

Rect _onPage(MarkRect rect, PdfPage page, Size size) {
  final (left, bottom, right, top) = rect;
  return PdfRect(
    left,
    top,
    right,
    bottom,
  ).toRectInDocument(page: page, pageRect: Offset.zero & size);
}

/// The first and the last character of [text] inside [rects], or null.
(int, int)? charactersIn(PdfPageText text, List<MarkRect> rects) {
  int? first, last;
  final length = math.min(text.fullText.length, text.charRects.length);
  for (var i = 0; i < length; i++) {
    final c = text.charRects[i];
    if (c.isEmpty) continue;
    final x = (c.left + c.right) / 2, y = (c.top + c.bottom) / 2;
    if (!rects.any((r) => x >= r.$1 && x <= r.$3 && y >= r.$2 && y <= r.$4)) {
      continue;
    }
    first ??= i;
    last = i;
  }
  return first == null ? null : (first, last!);
}

/// The character of [text] that is nearest to [point]. One on the same line counts as nearer.
int? characterAt(PdfPageText text, PdfPoint point) {
  int? best;
  var shortest = double.infinity;
  final length = math.min(text.fullText.length, text.charRects.length);
  for (var i = 0; i < length; i++) {
    final c = text.charRects[i];
    if (c.isEmpty) continue;
    final x = math.max(0, math.max(c.left - point.x, point.x - c.right));
    final y = math.max(0, math.max(c.bottom - point.y, point.y - c.top));
    final distance = x * x + 9.0 * y * y;
    if (distance < shortest) {
      shortest = distance;
      best = i;
    }
  }
  return best;
}

/// What a highlight or an underline shows after it was tapped: a handle at each end to change what
/// it covers, and buttons for its color and to remove it.
class MarkHandles extends StatefulWidget {
  const MarkHandles({
    super.key,
    required this.page,
    required this.pageRect,
    required this.mark,
    required this.text,
    required this.onChanged,
    required this.onColor,
    required this.onRemove,
    required this.onClose,
  });

  final PdfPage page;
  final Rect pageRect;
  final TextMark mark;
  final PdfPageText text;
  final void Function(List<MarkRect> rects, String text) onChanged;
  final VoidCallback onColor;
  final VoidCallback onRemove;
  final VoidCallback onClose;

  @override
  State<MarkHandles> createState() => _MarkHandlesState();
}

class _MarkHandlesState extends State<MarkHandles> {
  late (int, int)? _range = charactersIn(widget.text, widget.mark.rects);
  List<MarkRect>? _rects;
  Offset _at = Offset.zero;

  Size get _size => widget.pageRect.size;

  void _drag(Offset delta, {required bool first}) {
    final range = _range;
    if (range == null) return;
    _at += delta;
    final index = characterAt(
      widget.text,
      _at.toPdfPoint(page: widget.page, scaledPageSize: _size),
    );
    if (index == null) return;
    final next = first
        ? (math.min(index, range.$2), range.$2)
        : (range.$1, math.max(index, range.$1));
    if (next == range && _rects != null) return;
    setState(() {
      _range = next;
      _rects = linesOf(widget.text.charRects.sublist(next.$1, next.$2 + 1));
    });
  }

  void _done() {
    final rects = _rects, range = _range;
    if (rects == null || rects.isEmpty || range == null) return;
    widget.onChanged(
      rects,
      widget.text.fullText
          .substring(range.$1, range.$2 + 1)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
    );
  }

  Widget _handle(Offset at, {required bool first}) {
    const touch = 36.0;
    final color = Theme.of(context).colorScheme.primary;
    return Positioned(
      left: at.dx - touch / 2,
      top: at.dy - touch / 2,
      width: touch,
      height: touch,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => _at = at,
          onPanUpdate: (details) => _drag(details.delta, first: first),
          onPanEnd: (_) => _done(),
          child: Center(
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rects = [
      for (final rect in _rects ?? widget.mark.rects)
        _onPage(rect, widget.page, _size),
    ];
    if (rects.isEmpty) return const SizedBox.shrink();
    final color = Color(0xFF000000 | widget.mark.color);
    final top = rects.map((rect) => rect.top).reduce(math.min);
    final bottom = rects.map((rect) => rect.bottom).reduce(math.max);
    const barHeight = 40.0, barWidth = 122.0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: widget.onClose,
          ),
        ),
        if (_rects != null)
          for (final rect in rects)
            Positioned.fromRect(
              rect: rect,
              child: IgnorePointer(
                child: ColoredBox(color: color.withValues(alpha: .4)),
              ),
            ),
        if (_range != null) ...[
          _handle(rects.first.bottomLeft, first: true),
          _handle(rects.last.bottomRight, first: false),
        ],
        Positioned(
          left: rects.first.left
              .clamp(0, math.max(0, _size.width - barWidth))
              .toDouble(),
          top: top > barHeight + 8 ? top - barHeight - 8 : bottom + 22,
          child: GlassSurface(
            tier: GlassTier.frosted,
            borderRadius: 20,
            padding: const EdgeInsets.all(3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassIconButton(
                  icon: Icons.palette_outlined,
                  tooltip: 'Change color',
                  size: 34,
                  iconSize: 18,
                  onPressed: widget.onColor,
                ),
                GlassIconButton(
                  icon: Icons.delete_outline,
                  tooltip: 'Remove',
                  size: 34,
                  iconSize: 18,
                  onPressed: widget.onRemove,
                ),
                GlassIconButton(
                  icon: Icons.check,
                  tooltip: 'Done',
                  size: 34,
                  iconSize: 18,
                  onPressed: widget.onClose,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Lets the signs of notes on one page be dragged to another place.
class NoteHandles extends StatefulWidget {
  const NoteHandles({
    super.key,
    required this.page,
    required this.pageRect,
    required this.notes,
    required this.onMoved,
  });

  final PdfPage page;
  final Rect pageRect;
  final List<TextMark> notes;

  /// Tells the new upper left corner.
  final void Function(TextMark note, double x, double y) onMoved;

  @override
  State<NoteHandles> createState() => _NoteHandlesState();
}

class _NoteHandlesState extends State<NoteHandles> {
  TextMark? _dragged;
  Offset _moved = Offset.zero;

  void _drop(TextMark note, Rect from) {
    final size = widget.pageRect.size;
    PdfPoint point(Offset at) =>
        at.toPdfPoint(page: widget.page, scaledPageSize: size);
    final target = Offset(
      (from.center.dx + _moved.dx).clamp(0, size.width),
      (from.center.dy + _moved.dy).clamp(0, size.height),
    );
    final a = point(from.center), b = point(target);
    final (left, _, _, top) = note.rects.first;
    setState(() => _dragged = null);
    if ((target - from.center).distance < 3) return;
    widget.onMoved(note, left + b.x - a.x, top + b.y - a.y);
  }

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      for (final note in widget.notes)
        if (_onPage(note.rects.first, widget.page, widget.pageRect.size)
            case final rect)
          Positioned.fromRect(
            rect: identical(note, _dragged) ? rect.shift(_moved) : rect,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (_) => setState(() {
                  _dragged = note;
                  _moved = Offset.zero;
                }),
                onPanUpdate: (details) =>
                    setState(() => _moved += details.delta),
                onPanEnd: (_) => _drop(note, rect),
                onPanCancel: () {
                  if (_dragged != null) setState(() => _dragged = null);
                },
                child: identical(note, _dragged)
                    ? FittedBox(
                        child: Icon(
                          Icons.sticky_note_2,
                          color: Color(0xFF000000 | note.color),
                        ),
                      )
                    : null,
              ),
            ),
          ),
    ],
  );
}
