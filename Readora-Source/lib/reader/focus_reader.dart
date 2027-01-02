import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/look.dart';
import '../core/preferences.dart';
import '../ui/language.dart';
import 'page_reading.dart';
import 'text_look.dart';

/// Shows one paragraph, or one word, at a time. Returns the page, or the part of a book, that was
/// read last.
Future<int?> showFocusReader(
  BuildContext context, {
  required int first,
  required int count,
  required Future<List<Paragraph>> Function(int page) load,
}) => Navigator.of(context).push<int>(
  MaterialPageRoute(
    builder: (context) => FocusReader(first: first, count: count, load: load),
  ),
);

class FocusReader extends StatefulWidget {
  const FocusReader({
    super.key,
    required this.first,
    required this.count,
    required this.load,
  });

  final int first;
  final int count;
  final Future<List<Paragraph>> Function(int page) load;

  @override
  State<FocusReader> createState() => _FocusReaderState();
}

class _FocusReaderState extends State<FocusReader> {
  late int _page = widget.first;
  List<Paragraph> _text = const [];
  int _at = 0;
  bool _words = false;
  List<String> _split = const [];
  int _word = 0;
  Timer? _next;
  bool _loading = true;

  bool get _playing => _next != null;

  @override
  void initState() {
    super.initState();
    unawaited(_open(widget.first, 1));
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  /// Opens [page], or the next one in the direction of [by] that has text.
  Future<void> _open(int page, int by) async {
    setState(() => _loading = true);
    for (var at = page; at >= 1 && at <= widget.count; at += by) {
      List<Paragraph> text;
      try {
        text = await widget.load(at);
      } catch (_) {
        text = const [];
      }
      if (!mounted) return;
      text = [
        for (final paragraph in text)
          if (paragraph.text.trim().isNotEmpty) paragraph,
      ];
      if (text.isEmpty) continue;
      setState(() {
        _page = at;
        _text = text;
        _loading = false;
      });
      _show(by > 0 ? 0 : text.length - 1);
      return;
    }
    _pause();
    setState(() => _loading = false);
  }

  void _show(int at) => setState(() {
    _at = at;
    _word = 0;
    _split = _text[at].text.split(RegExp(r'\s+'))
      ..removeWhere((word) => word.isEmpty);
  });

  Future<void> _go(int by) async {
    if (_loading || _text.isEmpty) return;
    final next = _at + by;
    if (next >= 0 && next < _text.length) {
      _show(next);
    } else if (_page + by >= 1 && _page + by <= widget.count) {
      await _open(_page + by, by);
    } else {
      _pause();
    }
  }

  void _pause() {
    _next?.cancel();
    if (_next != null) setState(() => _next = null);
  }

  void _play() {
    if (_split.isEmpty) return;
    final word = _split[_word];
    // Long words, and the ends of sentences, need more time.
    final more =
        (word.length > 8 ? .4 : 0) +
        (RegExp(r'[.!?;:।]["”’)]*$').hasMatch(word)
            ? 1.0
            : word.endsWith(',')
            ? .4
            : 0);
    final time = 60000 / Look.wordSpeed.value * (1 + more);
    setState(() {
      _next = Timer(Duration(milliseconds: time.round()), () async {
        if (_word + 1 < _split.length) {
          setState(() => _word++);
        } else {
          await _go(1);
        }
        if (mounted && _next != null) _play();
      });
    });
  }

  void _toggle() => _playing ? _pause() : _play();

  void _step(bool forward) {
    if (!_words) {
      unawaited(_go(forward ? 1 : -1));
      return;
    }
    _pause();
    final next = _word + (forward ? 1 : -10);
    if (next >= _split.length || next < 0 && _word == 0) {
      unawaited(_go(forward ? 1 : -1));
    } else {
      setState(() => _word = math.max(0, next));
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.space when _words:
        _toggle();
      case LogicalKeyboardKey.space ||
          LogicalKeyboardKey.arrowRight ||
          LogicalKeyboardKey.arrowDown ||
          LogicalKeyboardKey.pageDown:
        _step(true);
      case LogicalKeyboardKey.arrowLeft ||
          LogicalKeyboardKey.arrowUp ||
          LogicalKeyboardKey.pageUp:
        _step(false);
      case LogicalKeyboardKey.escape:
        Navigator.pop(context, _page);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _wordView(ColorScheme scheme, TextStyle style) {
    if (_split.isEmpty) return const SizedBox.shrink();
    final word = _split[_word];
    final letters = word.characters.toList();
    // The eye rests a little before the middle.
    final middle = math.min(letters.length - 1, (letters.length * .35).floor());
    final large = style.copyWith(fontSize: style.fontSize! * 2, height: 1.3);
    return Row(
      children: [
        Expanded(
          child: Text.own(
            letters.take(middle).join(),
            textAlign: TextAlign.right,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: large,
          ),
        ),
        Text.own(letters[middle], style: large.copyWith(color: scheme.error)),
        Expanded(
          child: Text.own(
            letters.skip(middle + 1).join(),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: large,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<int>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) Navigator.pop(context, _page);
    },
    child: ListenableBuilder(
      listenable: Preferences.instance,
      builder: (context, _) => _body(context),
    ),
  );

  Widget _body(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final paragraph = _text.isEmpty ? null : _text[_at];
    final style = TextLook.apply(
      TextStyle(
        fontSize: Preferences.instance.bookSize * 1.15,
        height: Preferences.instance.bookLines,
        color: scheme.onSurface,
        fontWeight: paragraph?.heading ?? false ? FontWeight.w700 : null,
      ),
    );
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => Navigator.pop(context, _page)),
        title: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Paragraphs')),
            ButtonSegment(value: true, label: Text('Words')),
          ],
          selected: {_words},
          onSelectionChanged: (chosen) {
            _pause();
            setState(() => _words = chosen.first);
          },
        ),
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Text('$_page / ${widget.count}'),
            ),
          ),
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
                  onTapUp: (details) => _words
                      ? _toggle()
                      : _step(
                          details.localPosition.dx >
                              (context.size?.width ?? 0) * .3,
                        ),
                  onHorizontalDragEnd: (details) {
                    final speed = details.primaryVelocity ?? 0;
                    if (speed.abs() > 200) _step(speed < 0);
                  },
                  child: Center(
                    child: _loading
                        ? const CircularProgressIndicator()
                        : paragraph == null
                        ? const Text('There is no text here.')
                        : ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: _words
                                ? _wordView(scheme, style)
                                : SingleChildScrollView(
                                    padding: const EdgeInsets.all(28),
                                    child: Text.rich(
                                      TextSpan(
                                        children: TextLook.spans(
                                          paragraph.text,
                                          bold: Look.boldStarts.value,
                                        ),
                                      ),
                                      textAlign: TextLook.align,
                                      style: style,
                                    ),
                                  ),
                          ),
                  ),
                ),
              ),
              LinearProgressIndicator(
                value: _text.isEmpty ? 0 : (_at + 1) / _text.length,
                minHeight: 2,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: tr('Back'),
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => _step(false),
                    ),
                    if (_words) ...[
                      IconButton(
                        tooltip: tr(_playing ? 'Pause' : 'Continue'),
                        icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                        onPressed: _toggle,
                      ),
                      Expanded(
                        child: Slider(
                          value: Look.wordSpeed.value.toDouble().clamp(
                            100,
                            800,
                          ),
                          min: 100,
                          max: 800,
                          divisions: 28,
                          onChanged: (speed) =>
                              Look.wordSpeed.value = speed.round(),
                        ),
                      ),
                      Text('${Look.wordSpeed.value} words a minute'),
                    ] else
                      const Spacer(),
                    IconButton(
                      tooltip: tr('Continue'),
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => _step(true),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
