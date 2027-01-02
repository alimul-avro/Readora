import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:pdfrx/pdfrx.dart';

import '../core/look.dart';
import '../core/preferences.dart';
import 'page_reading.dart';
import 'text_look.dart';
import '../ui/language.dart';

/// Shows only the text of a PDF, in lines that fit the screen. Returns the page that was read
/// last.
Future<int?> showTextView(
  BuildContext context, {
  required PdfDocument document,
  required String title,
  required int page,
  required double size,
  required ValueChanged<double> onSize,
}) => Navigator.of(context).push<int>(
  MaterialPageRoute(
    builder: (context) => TextView(
      document: document,
      title: title,
      page: page,
      size: size,
      onSize: onSize,
    ),
  ),
);

class TextView extends StatefulWidget {
  const TextView({
    super.key,
    required this.document,
    required this.title,
    required this.page,
    required this.size,
    required this.onSize,
  });

  static const double minSize = 12, maxSize = 64, defaultSize = 17;

  final PdfDocument document;
  final String title;
  final int page;
  final double size;
  final ValueChanged<double> onSize;

  @override
  State<TextView> createState() => _TextViewState();
}

class _TextViewState extends State<TextView> {
  final _start = UniqueKey();
  final _viewport = GlobalKey();
  final _scroll = ScrollController();

  /// Only the headings, and how each paragraph begins.
  bool _short = false;
  final Map<int, List<Paragraph>> _texts = {};
  final Map<int, BuildContext> _built = {};
  late double _size = widget.size;
  late int _page = widget.page;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _turn(bool forward) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final by = math.max(80.0, position.viewportDimension - 56);
    unawaited(
      position.animateTo(
        (position.pixels + (forward ? by : -by)).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
      ),
    );
  }

  Future<void> _load(int page) async {
    List<Paragraph> text;
    try {
      text = paragraphsOf(
        await widget.document.pages[page - 1].loadStructuredText(
          ensureLoaded: true,
        ),
      );
    } catch (_) {
      text = const [];
    }
    if (mounted) setState(() => _texts[page] = text);
  }

  /// The page at the top of the screen.
  int _topPage() {
    final top = (_viewport.currentContext?.findRenderObject() as RenderBox?)
        ?.localToGlobal(Offset.zero)
        .dy;
    if (top == null) return _page;
    for (final page in _built.keys.toList()..sort()) {
      final context = _built[page]!;
      if (!context.mounted) continue;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize || !box.attached) continue;
      if (box.localToGlobal(Offset(0, box.size.height)).dy > top + 24) {
        return page;
      }
    }
    return _page;
  }

  void _setSize(double size) {
    setState(() => _size = size.clamp(TextView.minSize, TextView.maxSize));
    widget.onSize(_size);
  }

  Widget _pageText(int page) => _TextPage(
    key: ValueKey(page),
    page: page,
    size: _size,
    short: _short,
    text: _texts[page],
    load: _load,
    onBuilt: (context) => _built[page] = context,
    onGone: () => _built.remove(page),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Preferences.instance,
    builder: (context, _) => _view(context),
  );

  Widget _view(BuildContext context) {
    final count = widget.document.pages.length;
    return PopScope<int>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _topPage());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text.own(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15),
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: tr('Back to the pages'),
            onPressed: () => Navigator.pop(context, _topPage()),
          ),
          actions: [
            Center(child: Text('$_page / $count')),
            IconButton(
              icon: const Icon(Icons.short_text),
              isSelected: _short,
              tooltip: tr('Only headings and first lines'),
              onPressed: () => setState(() => _short = !_short),
            ),
            IconButton(
              icon: const Icon(Icons.text_decrease),
              tooltip: tr('Smaller text'),
              onPressed: () => _setSize(_size - 1),
            ),
            IconButton(
              icon: const Icon(Icons.text_increase),
              tooltip: tr('Larger text'),
              onPressed: () => _setSize(_size + 1),
            ),
          ],
        ),
        body: NotificationListener<ScrollUpdateNotification>(
          onNotification: (_) {
            final page = _topPage();
            if (page != _page) setState(() => _page = page);
            return false;
          },
          child: BookLook(
            mode: Look.bookMode,
            child: TextPager(
              onTurn: _turn,
              child: SelectionArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    // Pages before the first one grow upwards, so nothing jumps when they load.
                    child: CustomScrollView(
                      key: _viewport,
                      controller: _scroll,
                      physics: TextPager.physics,
                      center: _start,
                      slivers: [
                        SliverList.builder(
                          itemCount: widget.page - 1,
                          itemBuilder: (context, index) =>
                              _pageText(widget.page - 1 - index),
                        ),
                        SliverList.builder(
                          key: _start,
                          itemCount: count - widget.page + 1,
                          itemBuilder: (context, index) =>
                              _pageText(widget.page + index),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TextPage extends StatefulWidget {
  const _TextPage({
    super.key,
    required this.page,
    required this.size,
    required this.short,
    required this.text,
    required this.load,
    required this.onBuilt,
    required this.onGone,
  });

  final int page;
  final double size;
  final bool short;
  final List<Paragraph>? text;
  final Future<void> Function(int page) load;
  final void Function(BuildContext context) onBuilt;
  final VoidCallback onGone;

  @override
  State<_TextPage> createState() => _TextPageState();
}

class _TextPageState extends State<_TextPage> {
  static String _beginning(Paragraph paragraph) {
    final first = sentencesOf([paragraph]).firstOrNull ?? paragraph.text;
    return first.length < paragraph.text.trim().length ? '$first …' : first;
  }

  @override
  void initState() {
    super.initState();
    widget.onBuilt(context);
    if (widget.text == null) widget.load(widget.page);
  }

  @override
  void dispose() {
    widget.onGone();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    final scheme = Theme.of(context).colorScheme;
    final note = TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Look.marginLeft.value,
        10,
        Look.marginRight.value,
        10,
      ),
      child: text == null
          ? SizedBox(height: MediaQuery.sizeOf(context).height * .7)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Page ${widget.page}', style: note),
                const SizedBox(height: 8),
                if (text.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text('This page has no text.', style: note),
                  ),
                for (final paragraph in text)
                  Padding(
                    padding: EdgeInsets.only(bottom: widget.size * .7),
                    child: Text.rich(
                      TextSpan(
                        children: TextLook.spans(
                          widget.short && !paragraph.heading
                              ? _beginning(paragraph)
                              : paragraph.text,
                          bold: Look.boldStarts.value && !paragraph.heading,
                        ),
                      ),
                      textAlign: TextLook.align,
                      style: TextLook.apply(
                        TextStyle(
                          fontSize: widget.size * (paragraph.heading ? 1.2 : 1),
                          height: 1.5,
                          fontWeight: paragraph.heading
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
