import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:pdfrx/pdfrx.dart';

import '../ui/language.dart';

/// Flips quickly through a PDF with pages that are drawn roughly. Returns the page to read.
Future<int?> showSkim(BuildContext context, PdfDocument document, int page) =>
    Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (context) => SkimView(document: document, page: page),
      ),
    );

class SkimView extends StatefulWidget {
  const SkimView({super.key, required this.document, required this.page});

  final PdfDocument document;
  final int page;

  @override
  State<SkimView> createState() => _SkimViewState();
}

class _SkimViewState extends State<SkimView> {
  late int _page = widget.page;
  Timer? _flip;

  int get _count => widget.document.pages.length;

  @override
  void dispose() {
    _flip?.cancel();
    super.dispose();
  }

  void _go(int page) {
    final next = page.clamp(1, _count);
    if (next == _page) return;
    setState(() => _page = next);
  }

  void _toggle() {
    if (_flip != null) {
      _flip!.cancel();
      setState(() => _flip = null);
      return;
    }
    setState(
      () => _flip = Timer.periodic(const Duration(milliseconds: 450), (_) {
        _page >= _count ? _toggle() : _go(_page + 1);
      }),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.pageDown:
        _go(_page + 1);
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.pageUp:
        _go(_page - 1);
      case LogicalKeyboardKey.space:
        _toggle();
      case LogicalKeyboardKey.enter:
        Navigator.pop(context, _page);
      case LogicalKeyboardKey.escape:
        Navigator.pop(context);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('$_page / $_count'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _page),
          child: const Text('Read here'),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.pop(context, _page),
                onHorizontalDragUpdate: (details) {
                  // Each bit of the way is a page, so a long swipe flips through many.
                  final step = details.delta.dx;
                  if (step.abs() > 6) _go(_page + (step < 0 ? 1 : -1));
                },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: PdfPageView(
                    key: const ValueKey('skim'),
                    document: widget.document,
                    pageNumber: _page,
                    maximumDpi: 72,
                    decoration: const BoxDecoration(color: Colors.white),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                IconButton(
                  tooltip: tr(_flip == null ? 'Flip by itself' : 'Pause'),
                  icon: Icon(_flip == null ? Icons.play_arrow : Icons.pause),
                  onPressed: _toggle,
                ),
                Expanded(
                  child: Slider(
                    value: _page.toDouble(),
                    min: 1,
                    max: _count < 2 ? 2 : _count.toDouble(),
                    label: '$_page',
                    onChanged: (page) => _go(page.round()),
                  ),
                ),
                const SizedBox(width: 12),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
