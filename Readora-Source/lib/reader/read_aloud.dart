import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Text;

import '../platform/speech.dart';
import '../ui/liquid_glass.dart';
import '../ui/language.dart';

/// Reads a document aloud, sentence by sentence, and turns the pages.
class ReadAloud extends ChangeNotifier {
  ReadAloud({
    required this.pageCount,
    required this.sentencesOfPage,
    required this.onPage,
    this.onProblem,
    Speech? speech,
    this.rate = 1,
  }) : _speech = speech ?? Speech();

  static const double minRate = .5, maxRate = 3;

  final int pageCount;
  final Future<List<String>> Function(int page) sentencesOfPage;
  final void Function(int page) onPage;
  final void Function(String message)? onProblem;
  final Speech _speech;

  double rate;
  int _page = 0;
  int _index = 0;
  int _run = 0;
  bool _playing = false;
  bool _disposed = false;
  List<String> _sentences = const [];

  int get page => _page;
  bool get playing => _playing;
  String get sentence => _index < _sentences.length ? _sentences[_index] : '';

  Future<void> start(int page) async {
    _speech.stop();
    _page = page;
    _index = 0;
    _sentences = const [];
    final run = ++_run;
    _playing = true;
    final sentences = await sentencesOfPage(page);
    if (run != _run || _disposed) return;
    _sentences = sentences;
    await _read(run);
  }

  void toggle() {
    if (_playing) {
      _pause();
    } else {
      _playing = true;
      unawaited(_read(++_run));
    }
  }

  void _pause() {
    _run++;
    _playing = false;
    _speech.stop();
    notifyListeners();
  }

  /// Goes to the next sentence, or to the one before.
  void step(int by) {
    _speech.stop();
    _index = math.max(0, _index + by);
    if (_playing) {
      unawaited(_read(++_run));
    } else {
      _index = math.min(_index, math.max(0, _sentences.length - 1));
      notifyListeners();
    }
  }

  void setRate(double next) {
    rate = next.clamp(minRate, maxRate);
    notifyListeners();
    // The sentence starts again with the new speed.
    if (_playing) unawaited(_read(++_run));
  }

  Future<void> _read(int run) async {
    try {
      var empty = 0;
      while (run == _run && !_disposed) {
        while (_index >= _sentences.length) {
          if (_page >= pageCount || empty > 5) {
            _pause();
            if (empty > 5) {
              onProblem?.call('These pages have no text to read.');
            }
            return;
          }
          final next = await sentencesOfPage(_page + 1);
          if (run != _run || _disposed) return;
          _page++;
          _index = 0;
          _sentences = next;
          empty = next.isEmpty ? empty + 1 : 0;
          onPage(_page);
        }
        notifyListeners();
        final done = await _speech.speak(_sentences[_index], rate: rate);
        if (run != _run || _disposed) return;
        if (!done) {
          _pause();
          return;
        }
        _index++;
      }
    } catch (error) {
      if (run != _run || _disposed) return;
      _pause();
      onProblem?.call(
        error is StateError
            ? error.message
            : 'This device could not read the text aloud.',
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _run++;
    _speech.dispose();
    super.dispose();
  }
}

/// The controls while a PDF is read aloud, with the sentence that is read.
class ReadAloudBar extends StatelessWidget {
  const ReadAloudBar({
    super.key,
    required this.reading,
    required this.onRate,
    required this.onClose,
  });

  final ReadAloud reading;
  final ValueChanged<double> onRate;
  final VoidCallback onClose;

  void _change(double by) {
    reading.setRate(reading.rate + by);
    onRate(reading.rate);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reading,
    builder: (context, _) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: GlassSurface(
        tier: GlassTier.clear,
        borderRadius: 20,
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (reading.sentence.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text.own(
                  reading.sentence,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GlassIconButton(
                  icon: Icons.remove,
                  tooltip: 'Slower',
                  size: 36,
                  onPressed: () => _change(-.25),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '${(reading.rate * 100).round()}%',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                GlassIconButton(
                  icon: Icons.add,
                  tooltip: 'Faster',
                  size: 36,
                  onPressed: () => _change(.25),
                ),
                GlassIconButton(
                  icon: Icons.skip_previous,
                  tooltip: 'Previous sentence',
                  size: 36,
                  onPressed: () => reading.step(-1),
                ),
                GlassIconButton(
                  icon: reading.playing ? Icons.pause : Icons.play_arrow,
                  tooltip: reading.playing ? 'Pause' : 'Continue',
                  size: 36,
                  onPressed: reading.toggle,
                ),
                GlassIconButton(
                  icon: Icons.skip_next,
                  tooltip: 'Next sentence',
                  size: 36,
                  onPressed: () => reading.step(1),
                ),
                GlassIconButton(
                  icon: Icons.close,
                  tooltip: 'Stop reading aloud',
                  size: 36,
                  onPressed: onClose,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
