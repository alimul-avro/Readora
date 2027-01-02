import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../core/fold_text.dart';
import 'page_reading.dart';
import 'ready_pages.dart';

/// A place where the search found something. It doesn't keep the text of its page.
class SearchMatch {
  const SearchMatch(this.pageNumber, this.bounds, this.hit);

  final int pageNumber;
  final PdfRect bounds;
  final TextHit hit;
}

/// Searches the open PDF page by page, from the page that is read on.
class DocumentSearcher extends ChangeNotifier {
  DocumentSearcher(this._controller, {required this.reader});

  final PdfViewerController _controller;
  final PageReader Function(PdfDocument document) reader;

  PdfDocument? _document;
  SearchPattern? _pattern;
  List<List<SearchMatch>?> _pages = const [];
  List<SearchMatch>? _all;
  SearchMatch? _current;
  var _done = 0;
  var _run = 0;
  var _searching = false;
  var _disposed = false;

  /// What was found belongs to the PDF that it was found in.
  bool get _valid =>
      _controller.isReady && identical(_controller.document, _document);

  SearchPattern? get pattern => _valid ? _pattern : null;

  bool get isSearching => _searching && _valid;

  double? get searchProgress => _pages.isEmpty ? null : _done / _pages.length;

  List<SearchMatch> get matches =>
      _valid ? _all ??= [for (final page in _pages) ...?page] : const [];

  int? get currentIndex {
    final current = _current;
    if (current == null) return null;
    final at = matches.indexOf(current);
    return at < 0 ? null : at;
  }

  /// With [go], the view moves to the first place that is found.
  void start(SearchPattern pattern, {required int from, bool go = true}) {
    if (_disposed || !_controller.isReady) return;
    _clear();
    _document = _controller.document;
    _pattern = pattern;
    _pages = List.filled(_document!.pages.length, null);
    _searching = _pages.isNotEmpty;
    unawaited(_search(_document!, pattern, from, go));
    _tell();
  }

  void reset() {
    _clear();
    _tell();
  }

  void _clear() {
    _run++;
    _document = null;
    _pattern = null;
    _pages = const [];
    _all = null;
    _current = null;
    _done = 0;
    _searching = false;
  }

  void _tell() {
    if (_disposed) return;
    if (_controller.isReady) _controller.invalidate();
    notifyListeners();
  }

  Future<void> _search(
    PdfDocument document,
    SearchPattern pattern,
    int from,
    bool go,
  ) async {
    final run = _run;
    final count = _pages.length;
    final pages = reader(document);
    final watch = Stopwatch()..start();
    try {
      for (var i = 0; i < count; i++) {
        final number = (from - 1 + i) % count + 1;
        var found = const <SearchMatch>[];
        try {
          final text = await pages.text(number);
          found = [
            for (final match in pattern.allMatches(text.fullText))
              if (match.end > match.start)
                SearchMatch(
                  number,
                  text.charRects.boundingRect(
                    start: match.start,
                    end: match.end,
                  ),
                  textAround(text.fullText, match.start, match.end),
                ),
          ];
        } catch (_) {
          // A broken page doesn't stop the search in the others.
        }
        if (_disposed || run != _run) return;
        if (!_valid) return reset();
        _pages[number - 1] = found;
        _done++;
        if (found.isNotEmpty) _all = null;
        _searching = _done < count;
        final first = go && found.isNotEmpty;
        if (i == 0 || first || !_searching || watch.elapsedMilliseconds > 100) {
          watch.reset();
          _tell();
        }
        if (first) {
          go = false;
          unawaited(_show(found.first));
        }
      }
    } finally {
      await pages.close();
    }
  }

  Future<void> goTo(int index) async {
    if (index < 0 || index >= matches.length) return;
    await _show(matches[index]);
  }

  Future<void> next() => goTo((currentIndex ?? -1) + 1);

  Future<void> previous() => goTo((currentIndex ?? matches.length) - 1);

  Future<void> _show(SearchMatch match) async {
    final run = _run;
    _current = match;
    bool going() =>
        !_disposed && run == _run && _valid && identical(_current, match);
    await _document?.readyPage(match.pageNumber);
    if (!going()) return;
    await _controller.ensureVisible(
      _controller.calcRectForRectInsidePage(
        pageNumber: match.pageNumber,
        rect: match.bounds,
      ),
      margin: 50,
    );
    if (!going()) return;
    _controller.setCurrentPageNumber(match.pageNumber);
    _tell();
  }

  /// Marks the places on a page of the viewer.
  void paint(Canvas canvas, Rect pageRect, PdfPage page) {
    if (!_valid || page.pageNumber > _pages.length) return;
    final params = _controller.params;
    for (final match in _pages[page.pageNumber - 1] ?? const <SearchMatch>[]) {
      canvas.drawRect(
        match.bounds
            .toRect(page: page, scaledPageSize: pageRect.size)
            .shift(pageRect.topLeft),
        Paint()
          ..color = identical(match, _current)
              ? params.activeMatchTextColor ?? Colors.orange.withAlpha(127)
              : params.matchTextColor ?? Colors.yellow.withAlpha(127),
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _clear();
    super.dispose();
  }
}
