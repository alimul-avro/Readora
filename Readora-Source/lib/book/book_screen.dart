import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/fold_text.dart';
import '../core/look.dart';
import '../core/preferences.dart';
import '../markup/text_marks.dart' show highlightColors;
import '../platform/screen_light.dart';
import '../reader/comfort.dart';
import '../reader/focus_reader.dart';
import '../reader/immersive.dart';
import '../reader/merge_dialog.dart' show showColorChoice;
import '../reader/page_reading.dart';
import '../reader/read_aloud.dart';
import '../reader/reader_shortcuts.dart';
import '../reader/reading_info.dart';
import '../reader/screen_light_controls.dart';
import '../reader/text_look.dart';
import '../ui/liquid_glass.dart';
import 'book.dart';
import 'book_notes.dart';
import '../ui/language.dart';

/// A picture of a book for an [Image].
class BookImage extends ImageProvider<BookImage> {
  const BookImage(this.picture);

  final Picture picture;

  @override
  Future<BookImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(BookImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(
        codec: () async {
          final bytes = await key.picture.load();
          return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
        }(),
        scale: 1,
      );

  @override
  bool operator ==(Object other) =>
      other is BookImage && other.picture == picture;

  @override
  int get hashCode => picture.hashCode;
}

typedef _Found = ({int block, int start, int end});

/// Shows a book: text that fits the screen, or the pages of a comic.
class BookScreen extends StatefulWidget {
  const BookScreen({
    super.key,
    required this.book,
    required this.name,
    required this.notes,
    required this.onSave,
    required this.onLink,
    required this.onSettings,
    this.onLook,
    this.readingRate = 1,
    this.onRate,
  });

  final Book book;
  final String name;
  final BookNotes notes;

  /// Keeps the notes and how much was read, in percent.
  final Future<void> Function(BookNotes notes, int percent) onSave;

  /// Opens an address outside the book.
  final void Function(Uri link) onLink;
  final Future<void> Function() onSettings;

  /// Opens the choices for fonts, spacing and modes.
  final Future<void> Function()? onLook;
  final double readingRate;
  final ValueChanged<double>? onRate;

  @override
  State<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends State<BookScreen> with WidgetsBindingObserver {
  static const double minSize = 12, maxSize = 64;

  final _scaffold = GlobalKey<ScaffoldState>();
  final _viewport = GlobalKey();
  final _start = UniqueKey();
  final _selection = GlobalKey<SelectionAreaState>();
  final _scroll = ScrollController();
  final _query = TextEditingController();
  final _keys = FocusNode();

  /// The paragraphs that exist now.
  final Map<int, _ParagraphState> _built = {};
  final ValueNotifier<int> _top = ValueNotifier(0);

  /// The paragraph that the list begins with. Those before it grow upwards, so nothing jumps.
  late int _anchor = notes.block;
  final List<int> _back = [];
  Timer? _saveTimer;
  bool _looking = false;
  bool _fullScreen = false;
  bool _searching = false;
  List<_Found> _found = const [];
  int _foundAt = -1;
  int _run = 0;
  ReadAloud? _reading;
  int _readingBlock = -1;

  Book get book => widget.book;
  BookNotes get notes => widget.notes;
  Preferences get _prefs => Preferences.instance;
  int get _percent => book.blocks.length < 2
      ? 100
      : ((_top.value + 1) * 100 / book.blocks.length).ceil().clamp(1, 100);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prefs.addListener(_changed);
    _top.value = notes.block;
    if (notes.down > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final height = _built[_anchor]?.height;
        if (height != null && _scroll.hasClients) {
          _scroll.jumpTo(height * notes.down);
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _prefs.removeListener(_changed);
    _saveTimer?.cancel();
    unawaited(widget.onSave(notes, _percent));
    _reading?.dispose();
    _scroll.dispose();
    _query.dispose();
    _keys.dispose();
    _top.dispose();
    if (_fullScreen) unawaited(ImmersiveMode.exit());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _saveNow();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  // The place ---------------------------------------------------------------

  /// Looks when the paragraphs are where the scrolling puts them.
  void _lookSoon() {
    if (_looking) return;
    _looking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _looking = false;
      if (mounted) _look();
    });
  }

  void _look() {
    final top = (_viewport.currentContext?.findRenderObject() as RenderBox?)
        ?.localToGlobal(Offset.zero)
        .dy;
    if (top == null) return;
    for (final index in _built.keys.toList()..sort()) {
      final box = _built[index]!.box;
      if (box == null) continue;
      final at = box.localToGlobal(Offset.zero).dy;
      if (at + box.size.height <= top + 4) continue;
      notes
        ..block = index
        ..down = box.size.height == 0
            ? 0
            : ((top - at) / box.size.height).clamp(0, 1);
      _top.value = index;
      _save();
      return;
    }
  }

  void _save() {
    _saveTimer ??= Timer(const Duration(seconds: 2), _saveNow);
  }

  void _saveNow() {
    _saveTimer?.cancel();
    _saveTimer = null;
    unawaited(widget.onSave(notes, _percent));
  }

  void _goTo(int block, {bool remember = true}) {
    if (remember && (_top.value - block).abs() > 2) _back.add(_top.value);
    setState(() => _anchor = block.clamp(0, book.blocks.length - 1));
    if (_scroll.hasClients) _scroll.jumpTo(0);
    notes
      ..block = _anchor
      ..down = 0;
    _top.value = _anchor;
    _save();
    // What was beside it is put away only now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _look();
    });
  }

  void _turn(bool forward) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final by = math.max(80.0, position.viewportDimension - 56);
    final target = (position.pixels + (forward ? by : -by)).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      unawaited(
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  void _follow(String link) {
    if (book.anchors[link] ?? book.anchors[link.split('#').first]
        case final block?) {
      _goTo(block);
      return;
    }
    if (Uri.tryParse(link) case final uri? when uri.hasScheme) {
      widget.onLink(uri);
    }
  }

  void _say(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.maybeOf(context)
      ?..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          action: action,
          behavior: SnackBarBehavior.floating,
          persist: false,
        ),
      );
  }

  // Bookmarks and highlights --------------------------------------------------

  void _toggleBookmark() {
    final block = _top.value;
    final before = notes.places.length;
    setState(() => notes.places.removeWhere((place) => place.block == block));
    if (notes.places.length == before) {
      var title = book.blocks[block].text.replaceAll(RegExp(r'\s+'), ' ');
      if (title.isEmpty) title = book.chapterAt(block);
      if (title.isEmpty) title = 'Page ${block + 1}';
      if (title.length > 70) title = '${title.substring(0, 70)}…';
      setState(
        () => notes.places
          ..add(BookPlace(title, block))
          ..sort((a, b) => a.block.compareTo(b.block)),
      );
      _say('Bookmark added.');
    } else {
      _say('Bookmark removed.');
    }
    _save();
  }

  Future<void> _renameBookmark(BookPlace place) async {
    final title = await _ask('Rename bookmark', place.title);
    if (title == null || title.trim().isEmpty || !mounted) return;
    final at = notes.places.indexOf(place);
    if (at < 0) return;
    setState(() => notes.places[at] = BookPlace(title.trim(), place.block));
    _save();
  }

  Future<String?> _ask(String title, String text) {
    final input = TextEditingController(text: text);
    return showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: Text(title),
        content: TextField(
          controller: input,
          autofocus: true,
          minLines: 1,
          maxLines: 6,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, input.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  /// Makes the selected text a highlight, with a note when [withNote].
  Future<void> _highlight({bool withNote = false}) async {
    final parts = <_Found>[
      for (final index in _built.keys.toList()..sort())
        if (_built[index]!.selected case final range?)
          (block: index, start: range.$1, end: range.$2),
    ];
    if (parts.isEmpty) {
      _say('Select some text first.');
      return;
    }
    _selection.currentState?.selectableRegion.clearSelection();
    var note = '';
    if (withNote) {
      note = (await _ask('Note', ''))?.trim() ?? '';
      if (note.isEmpty || !mounted) return;
    }
    final id = DateTime.now().microsecondsSinceEpoch;
    setState(() {
      for (final (index, part) in parts.indexed) {
        notes.marks.add(
          BookMark(
            id: id,
            block: part.block,
            start: part.start,
            end: part.end,
            color: _prefs.bookColor,
            note: index == 0 ? note : '',
          ),
        );
      }
      _sortMarks();
    });
    _save();
  }

  void _sortMarks() => notes.marks.sort(
    (a, b) => a.block != b.block
        ? a.block.compareTo(b.block)
        : a.start.compareTo(b.start),
  );

  void _removeMark(int id) {
    final gone = notes.marks.where((mark) => mark.id == id).toList();
    setState(() => notes.marks.removeWhere((mark) => mark.id == id));
    _save();
    _say(
      'Highlight removed.',
      action: SnackBarAction(
        label: tr('Undo'),
        onPressed: () {
          if (!mounted) return;
          setState(() {
            notes.marks.addAll(gone);
            _sortMarks();
          });
          _save();
        },
      ),
    );
  }

  String _textOf(int id) => [
    for (final mark in notes.marks)
      if (mark.id == id)
        book.blocks[mark.block].text.substring(
          math.min(mark.start, book.blocks[mark.block].text.length),
          math.min(mark.end, book.blocks[mark.block].text.length),
        ),
  ].join(' ');

  Future<void> _openMark(BookMark mark) async {
    final first = notes.marks.firstWhere(
      (other) => other.id == mark.id,
      orElse: () => mark,
    );
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('Highlight'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.own(
                _textOf(mark.id),
                maxLines: 8,
                overflow: TextOverflow.fade,
              ),
              if (first.note.isNotEmpty) ...[
                const Divider(),
                SelectableText(first.note),
              ],
            ],
          ),
        ),
        actions: [
          GlassIconButton(
            icon: Icons.delete_outline,
            tooltip: 'Remove',
            onPressed: () => Navigator.pop(context, 'remove'),
          ),
          GlassIconButton(
            icon: Icons.palette_outlined,
            tooltip: 'Change color',
            onPressed: () => Navigator.pop(context, 'color'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'note'),
            child: Text(first.note.isEmpty ? 'Add note' : 'Edit note'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'remove':
        _removeMark(mark.id);
      case 'color':
        final color = (await showColorChoice(
          context,
          title: 'Color',
          colors: highlightColors,
          current: mark.color,
        ))?.color;
        if (color == null || !mounted) return;
        _prefs.bookColor = color;
        setState(
          () => notes.marks = [
            for (final other in notes.marks)
              other.id == mark.id ? other.changed(color: color) : other,
          ],
        );
        _save();
      case 'note':
        final note = await _ask('Note', first.note);
        if (note == null || !mounted) return;
        setState(
          () => notes.marks = [
            for (final other in notes.marks)
              identical(other, first)
                  ? other.changed(note: note.trim())
                  : other,
          ],
        );
        _save();
    }
  }

  void _copyMarks() {
    final ids = {for (final mark in notes.marks) mark.id};
    if (ids.isEmpty) {
      _say('This book has no highlights.');
      return;
    }
    final out = StringBuffer();
    for (final id in ids) {
      final first = notes.marks.firstWhere((mark) => mark.id == id);
      final chapter = book.chapterAt(first.block);
      if (chapter.isNotEmpty) out.writeln(chapter);
      out.writeln(_textOf(id));
      if (first.note.isNotEmpty) out.writeln('— ${first.note}');
      out.writeln();
    }
    unawaited(Clipboard.setData(ClipboardData(text: '$out')));
    _say('Highlights copied as text.');
  }

  // Search --------------------------------------------------------------------

  Future<void> _search(String query) async {
    final run = ++_run;
    final found = <_Found>[];
    setState(() {
      _found = const [];
      _foundAt = -1;
    });
    if (query.trim().isEmpty) return;
    final pattern = SearchPattern(
      query.trim(),
      wholeWords: _prefs.wholeWords,
      plain: _prefs.plainSearch,
    );
    final watch = Stopwatch()..start();
    for (final (index, block) in book.blocks.indexed) {
      for (final match in pattern.allMatches(block.text)) {
        found.add((block: index, start: match.start, end: match.end));
      }
      if (found.length > 5000) break;
      if (watch.elapsedMilliseconds < 8) continue;
      // Lets the screen stay smooth.
      await Future<void>.delayed(Duration.zero);
      if (run != _run || !mounted) return;
      watch.reset();
    }
    if (run != _run || !mounted) return;
    setState(() => _found = found);
    if (found.isEmpty) return;
    final next = found.indexWhere((match) => match.block >= _top.value);
    _showFound(next < 0 ? 0 : next);
  }

  void _showFound(int index) {
    if (_found.isEmpty) return;
    final at = index % _found.length;
    final first = _foundAt < 0;
    setState(() => _foundAt = at);
    if (_built[_found[at].block]?.isVisible(_viewport) ?? false) return;
    _goTo(_found[at].block, remember: first);
  }

  void _openSearch() => setState(() => _searching = true);

  void _closeSearch() {
    _run++;
    setState(() {
      _searching = false;
      _found = const [];
      _foundAt = -1;
    });
    _keys.requestFocus();
  }

  // Reading aloud ---------------------------------------------------------------

  void _toggleReading() {
    if (_reading != null) {
      _stopReading();
      return;
    }
    if (book.comic) {
      _say('This book has no text to read aloud.');
      return;
    }
    final reading = ReadAloud(
      pageCount: book.blocks.length,
      sentencesOfPage: (page) async {
        final block = book.blocks[page - 1];
        return block.text.isEmpty
            ? const []
            : sentencesOf([
                (text: block.text, heading: block.kind == BlockKind.heading),
              ]);
      },
      rate: widget.readingRate,
      onProblem: _say,
      onPage: (page) {
        if (!mounted) return;
        setState(() => _readingBlock = page - 1);
        if (!(_built[page - 1]?.isVisible(_viewport) ?? false)) {
          _goTo(page - 1, remember: false);
        }
      },
    );
    setState(() {
      _reading = reading;
      _readingBlock = _top.value;
    });
    unawaited(reading.start(_top.value + 1));
  }

  void _stopReading() {
    final reading = _reading;
    setState(() {
      _reading = null;
      _readingBlock = -1;
    });
    reading?.dispose();
  }

  Future<void> _focusReading() async {
    if (book.comic) {
      _say('This book has no text.');
      return;
    }
    final read = await showFocusReader(
      context,
      first: _top.value + 1,
      count: book.blocks.length,
      load: (page) async {
        final block = book.blocks[page - 1];
        return [(text: block.text, heading: block.kind == BlockKind.heading)];
      },
    );
    if (read != null && mounted) _goTo(read - 1);
  }

  // Keys ------------------------------------------------------------------------

  void _setSize(double by) =>
      _prefs.bookSize = (_prefs.bookSize + by).clamp(minSize, maxSize);

  Future<void> _toggleFullScreen() async {
    setState(() => _fullScreen = !_fullScreen);
    await (_fullScreen ? ImmersiveMode.enter() : ImmersiveMode.exit());
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final action = ReaderShortcuts.resolve(event, readerOpen: true);
    switch (action) {
      case ReaderShortcutAction.nextPage || ReaderShortcutAction.nextScreen:
        _turn(true);
      case ReaderShortcutAction.previousPage ||
          ReaderShortcutAction.previousScreen:
        _turn(false);
      case ReaderShortcutAction.firstPage:
        _goTo(0);
      case ReaderShortcutAction.lastPage:
        _goTo(book.blocks.length - 1);
      case ReaderShortcutAction.zoomIn:
        _setSize(1);
      case ReaderShortcutAction.zoomOut:
        _setSize(-1);
      case ReaderShortcutAction.resetZoom:
        _prefs.bookSize = Preferences.normalBookSize;
      case ReaderShortcutAction.openSearch:
        _openSearch();
      case ReaderShortcutAction.nextMatch:
        _showFound(_foundAt + 1);
      case ReaderShortcutAction.previousMatch:
        _showFound(_foundAt - 1);
      case ReaderShortcutAction.toggleBookmarkCurrentPage:
        _toggleBookmark();
      case ReaderShortcutAction.toggleBookmarkPanel ||
          ReaderShortcutAction.showMarks:
        _scaffold.currentState?.openDrawer();
      case ReaderShortcutAction.highlight:
        unawaited(_highlight());
      case ReaderShortcutAction.addNote:
        unawaited(_highlight(withNote: true));
      case ReaderShortcutAction.exportMarks:
        _copyMarks();
      case ReaderShortcutAction.readAloud:
        _toggleReading();
      case ReaderShortcutAction.toggleFullScreen:
        unawaited(_toggleFullScreen());
      case ReaderShortcutAction.openSettings:
        unawaited(widget.onSettings());
      case ReaderShortcutAction.lookSettings:
        unawaited(widget.onLook?.call());
      case ReaderShortcutAction.focusReading:
        unawaited(_focusReading());
      case ReaderShortcutAction.screenBrighter:
        unawaited(ScreenLight.instance.change(ScreenLight.step));
      case ReaderShortcutAction.screenDarker:
        unawaited(ScreenLight.instance.change(-ScreenLight.step));
      case ReaderShortcutAction.lowestLight:
        unawaited(ScreenLight.instance.toggleLowest());
      case ReaderShortcutAction.lockTouch:
        ComfortLayer.locked.value = true;
      case ReaderShortcutAction.oneHanded:
        ComfortLayer.oneHanded.value = !ComfortLayer.oneHanded.value;
      case ReaderShortcutAction.historyBack when _back.isNotEmpty:
        _goTo(_back.removeLast(), remember: false);
      case ReaderShortcutAction.closeTab:
        Navigator.pop(context);
      case ReaderShortcutAction.escape:
        if (_searching) {
          _closeSearch();
        } else if (_fullScreen) {
          unawaited(_toggleFullScreen());
        } else if (_reading != null) {
          _stopReading();
        } else {
          Navigator.maybePop(context);
        }
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // What it looks like ------------------------------------------------------------

  Widget _paragraph(int index) => _Paragraph(
    key: ValueKey(index),
    screen: this,
    index: index,
    block: book.blocks[index],
    size: _prefs.bookSize,
    lines: _prefs.bookLines,
    serif: _prefs.bookSerif,
    width: _prefs.bookWidth,
    marks: [
      for (final mark in notes.marks)
        if (mark.block == index) mark,
    ],
    found: [
      for (final (at, match) in _found.indexed)
        if (match.block == index)
          (start: match.start, end: match.end, now: at == _foundAt),
    ],
    reading: index == _readingBlock ? _reading : null,
  );

  @override
  Widget build(BuildContext context) {
    final count = book.blocks.length;
    final bookmarked = notes.places.any((place) => place.block == _top.value);
    final title = book.title.isEmpty ? widget.name : book.title;
    return PopScope(
      canPop: !_searching && !_fullScreen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_searching) {
          _closeSearch();
        } else {
          unawaited(_toggleFullScreen());
        }
      },
      child: Focus(
        focusNode: _keys,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          key: _scaffold,
          drawer: _Places(screen: this),
          appBar: _fullScreen
              ? null
              : _searching
              ? _searchBar()
              : AppBar(
                  leading: const BackButton(),
                  titleSpacing: 0,
                  title: Text.own(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15),
                  ),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.toc),
                      tooltip: tr('Contents, bookmarks and highlights'),
                      onPressed: () => _scaffold.currentState?.openDrawer(),
                    ),
                    IconButton(
                      icon: Icon(
                        bookmarked
                            ? Icons.bookmark
                            : Icons.bookmark_add_outlined,
                      ),
                      tooltip: tr(
                        bookmarked ? 'Remove bookmark' : 'Add bookmark',
                      ),
                      onPressed: _toggleBookmark,
                    ),
                    if (!book.comic)
                      IconButton(
                        icon: const Icon(Icons.search),
                        tooltip: tr('Search'),
                        onPressed: _openSearch,
                      ),
                    PopupMenuButton<VoidCallback>(
                      tooltip: tr('More'),
                      onSelected: (action) => action(),
                      itemBuilder: (context) => [
                        for (final (label, action) in [
                          ('Text and width…', _showLook),
                          if (widget.onLook case final onLook?)
                            (
                              'Fonts, spacing and modes…',
                              () => unawaited(onLook()),
                            ),
                          if (!book.comic)
                            (
                              'One paragraph or word…',
                              () => unawaited(_focusReading()),
                            ),
                          (
                            'Lock touches',
                            () => ComfortLayer.locked.value = true,
                          ),
                          (
                            'Brightness of the screen',
                            () => unawaited(showScreenLight(context)),
                          ),
                          if (!book.comic) ...[
                            (
                              _reading == null
                                  ? 'Read aloud'
                                  : 'Stop reading aloud',
                              _toggleReading,
                            ),
                            ('Copy all highlights', _copyMarks),
                          ],
                          if (_back.isNotEmpty)
                            (
                              'Back to where you were',
                              () => _goTo(_back.removeLast(), remember: false),
                            ),
                          ('Full screen', _toggleFullScreen),
                          ('Settings…', widget.onSettings),
                        ])
                          PopupMenuItem(value: action, child: Text(label)),
                      ],
                    ),
                  ],
                ),
          body: Stack(
            children: [
              Positioned.fill(
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is ScrollUpdateNotification) _lookSoon();
                    return false;
                  },
                  child: BookLook(
                    mode: book.comic ? Look.comicMode : Look.bookMode,
                    child: TextPager(
                      onTurn: _turn,
                      child: SelectionArea(
                        key: _selection,
                        contextMenuBuilder: (context, region) =>
                            AdaptiveTextSelectionToolbar.buttonItems(
                              anchors: region.contextMenuAnchors,
                              buttonItems: [
                                ...region.contextMenuButtonItems,
                                for (final (label, note) in const [
                                  ('Highlight', false),
                                  ('Note', true),
                                ])
                                  ContextMenuButtonItem(
                                    label: tr(label),
                                    onPressed: () {
                                      region.hideToolbar();
                                      unawaited(_highlight(withNote: note));
                                    },
                                  ),
                              ],
                            ),
                        child: CustomScrollView(
                          key: _viewport,
                          controller: _scroll,
                          physics: TextPager.physics,
                          center: _start,
                          slivers: [
                            SliverList.builder(
                              itemCount: _anchor,
                              itemBuilder: (context, index) =>
                                  _paragraph(_anchor - 1 - index),
                            ),
                            SliverList.builder(
                              key: _start,
                              itemCount: count - _anchor + 1,
                              itemBuilder: (context, index) =>
                                  index == count - _anchor
                                  ? const SizedBox(height: 120)
                                  : _paragraph(_anchor + index),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_fullScreen && (Look.clock.value || Look.chapterName.value))
                Positioned(
                  left: 10,
                  right: 10,
                  top: MediaQuery.paddingOf(context).top + 6,
                  child: ValueListenableBuilder(
                    valueListenable: _top,
                    builder: (context, top, _) => ReadingInfo(
                      chapter: Look.chapterName.value
                          ? book.chapterAt(top)
                          : '',
                      page: '$_percent %',
                    ),
                  ),
                ),
              if (_reading case final reading?)
                Positioned(
                  left: 8,
                  right: 8,
                  bottom: 12,
                  child: Center(
                    child: ReadAloudBar(
                      reading: reading,
                      onRate: (rate) => widget.onRate?.call(rate),
                      onClose: _stopReading,
                    ),
                  ),
                ),
            ],
          ),
          bottomNavigationBar: _fullScreen
              ? null
              : ValueListenableBuilder(
                  valueListenable: _top,
                  builder: (context, top, _) => _Progress(
                    chapter: book.chapterAt(top),
                    percent: _percent,
                    at: top,
                    count: count,
                    comic: book.comic,
                    onGo: _goTo,
                  ),
                ),
        ),
      ),
    );
  }

  AppBar _searchBar() => AppBar(
    leading: IconButton(
      icon: const Icon(Icons.arrow_back),
      tooltip: tr('Close search'),
      onPressed: _closeSearch,
    ),
    titleSpacing: 0,
    title: TextField(
      controller: _query,
      autofocus: true,
      decoration: InputDecoration(
        hintText: tr('Search in this book'),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
      ),
      textInputAction: TextInputAction.search,
      onSubmitted: (query) => unawaited(_search(query)),
    ),
    actions: [
      Center(
        child: Text(
          _found.isEmpty ? '' : '${_foundAt + 1} / ${_found.length}',
          style: const TextStyle(fontSize: 12),
        ),
      ),
      IconButton(
        icon: const Icon(Icons.keyboard_arrow_up),
        tooltip: tr('Previous result'),
        onPressed: _found.isEmpty ? null : () => _showFound(_foundAt - 1),
      ),
      IconButton(
        icon: const Icon(Icons.keyboard_arrow_down),
        tooltip: tr('Next result'),
        onPressed: _found.isEmpty ? null : () => _showFound(_foundAt + 1),
      ),
    ],
  );

  Future<void> _showLook() => showDialog<void>(
    context: context,
    builder: (context) => ListenableBuilder(
      listenable: _prefs,
      builder: (context, _) => GlassDialog(
        title: const Text('Text and width'),
        content: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (label, value, least, most, set) in [
                if (!book.comic) ...[
                  (
                    'Size',
                    _prefs.bookSize,
                    minSize,
                    maxSize,
                    (double v) => _prefs.bookSize = v,
                  ),
                  (
                    'Line spacing',
                    _prefs.bookLines,
                    1.1,
                    2.4,
                    (double v) => _prefs.bookLines = v,
                  ),
                ],
                (
                  'Width',
                  _prefs.bookWidth,
                  360.0,
                  1400.0,
                  (double v) => _prefs.bookWidth = v,
                ),
              ])
                Row(
                  children: [
                    SizedBox(width: 96, child: Text(label)),
                    Expanded(
                      child: Slider(
                        value: value.clamp(least, most),
                        min: least,
                        max: most,
                        label: tr(label),
                        onChanged: set,
                      ),
                    ),
                  ],
                ),
              if (!book.comic)
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Letters with serifs'),
                  value: _prefs.bookSerif,
                  onChanged: (on) => _prefs.bookSerif = on,
                ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    ),
  );
}

class _Paragraph extends StatefulWidget {
  const _Paragraph({
    super.key,
    required this.screen,
    required this.index,
    required this.block,
    required this.size,
    required this.lines,
    required this.serif,
    required this.width,
    required this.marks,
    required this.found,
    required this.reading,
  });

  final _BookScreenState screen;
  final int index;
  final Block block;
  final double size;
  final double lines;
  final bool serif;
  final double width;
  final List<BookMark> marks;
  final List<({int start, int end, bool now})> found;
  final ReadAloud? reading;

  @override
  State<_Paragraph> createState() => _ParagraphState();
}

class _ParagraphState extends State<_Paragraph> {
  final _selection = SelectionListenerNotifier();
  final List<TapGestureRecognizer> _taps = [];

  RenderBox? get box {
    if (!mounted) return null;
    final box = context.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  double? get height => box?.size.height;

  /// What is selected of this paragraph.
  (int, int)? get selected {
    if (!_selection.registered) return null;
    final range = _selection.selection.range;
    if (range == null) return null;
    final length = widget.block.text.length;
    final a = math.min(range.startOffset, range.endOffset).clamp(0, length);
    final b = math.max(range.startOffset, range.endOffset).clamp(0, length);
    return a == b ? null : (a, b);
  }

  /// Whether its beginning is on the screen.
  bool isVisible(GlobalKey viewport) {
    final own = box;
    final around = viewport.currentContext?.findRenderObject();
    if (own == null || around is! RenderBox) return false;
    final top = own.localToGlobal(Offset.zero, ancestor: around).dy;
    return top >= 0 && top < around.size.height * .8;
  }

  @override
  void initState() {
    super.initState();
    widget.screen._built[widget.index] = this;
  }

  @override
  void dispose() {
    final built = widget.screen._built;
    if (identical(built[widget.index], this)) built.remove(widget.index);
    _letGo();
    _selection.dispose();
    super.dispose();
  }

  void _letGo() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  TapGestureRecognizer _tap(VoidCallback onTap) {
    final tap = TapGestureRecognizer()..onTap = onTap;
    _taps.add(tap);
    return tap;
  }

  /// The text, cut wherever its look changes.
  List<InlineSpan> _spans(ColorScheme scheme, String sentence) {
    final block = widget.block;
    final text = block.text;
    final from = sentence.isEmpty ? -1 : text.indexOf(sentence);
    final bold = Look.boldStarts.value && block.kind != BlockKind.code
        ? TextLook.boldStarts(text)
        : null;
    final cuts = <int>{
      0,
      text.length,
      for (final run in block.runs) ...[run.start, run.end],
      for (final mark in widget.marks) ...[mark.start, mark.end],
      for (final match in widget.found) ...[match.start, match.end],
      if (from >= 0) ...[from, from + sentence.length],
      if (bold != null)
        for (var i = 1; i < bold.length; i++)
          if (bold[i] != bold[i - 1]) i,
    }.where((cut) => cut >= 0 && cut <= text.length).toList()..sort();
    final dark = scheme.brightness == Brightness.dark;
    return [
      for (var i = 0; i + 1 < cuts.length; i++)
        () {
          final start = cuts[i], end = cuts[i + 1];
          bool covers(int a, int b) => a <= start && b >= end;
          final run = block.runs
              .where((run) => covers(run.start, run.end))
              .firstOrNull;
          final mark = widget.marks
              .where((mark) => covers(mark.start, mark.end))
              .lastOrNull;
          final match = widget.found
              .where((match) => covers(match.start, match.end))
              .firstOrNull;
          final style = run?.style ?? 0;
          bool has(int bit) => style & bit != 0;
          final link = run?.link;
          final onTap = link != null
              ? () => widget.screen._follow(link)
              : mark != null
              ? () => unawaited(widget.screen._openMark(mark))
              : null;
          return TextSpan(
            text: text.substring(start, end),
            recognizer: onTap == null ? null : _tap(onTap),
            mouseCursor: onTap == null ? null : SystemMouseCursors.click,
            style: TextStyle(
              fontWeight: has(RunStyle.bold) || bold?[start] == 1
                  ? FontWeight.w700
                  : null,
              fontStyle: has(RunStyle.italic) ? FontStyle.italic : null,
              fontFamily: has(RunStyle.code) ? 'monospace' : null,
              fontFamilyFallback: has(RunStyle.code)
                  ? const ['Consolas', 'Courier New']
                  : null,
              fontFeatures: has(RunStyle.above)
                  ? const [FontFeature.superscripts()]
                  : has(RunStyle.below)
                  ? const [FontFeature.subscripts()]
                  : null,
              fontSize: has(RunStyle.above | RunStyle.below)
                  ? widget.size * .8
                  : null,
              color: link != null ? scheme.primary : null,
              decoration:
                  has(RunStyle.underline) ||
                      mark != null && mark.note.isNotEmpty
                  ? TextDecoration.underline
                  : null,
              backgroundColor: match != null
                  ? scheme.primary.withValues(alpha: match.now ? .55 : .25)
                  : mark != null
                  ? Color(0xFF000000 | mark.color)
                        .withValues(alpha: dark ? .35 : .5)
                  : from >= 0 && covers(from, from + sentence.length)
                  ? scheme.primary.withValues(alpha: .18)
                  : null,
            ),
          );
        }(),
    ];
  }

  Widget _text(ColorScheme scheme, String sentence) {
    _letGo();
    final block = widget.block;
    final heading = block.kind == BlockKind.heading;
    final code = block.kind == BlockKind.code;
    final text = Text.rich(
      TextSpan(children: _spans(scheme, sentence)),
      textAlign: block.centered
          ? TextAlign.center
          : code
          ? TextAlign.start
          : TextLook.align,
      style: (code ? (TextStyle style) => style : TextLook.apply)(
        TextStyle(
          fontSize:
              widget.size *
              switch (block.kind) {
                BlockKind.heading => const [
                  1.6,
                  1.4,
                  1.25,
                  1.15,
                  1.05,
                  1.0,
                ][(block.level - 1).clamp(0, 5)],
                BlockKind.code => .85,
                _ => 1,
              },
          height: heading ? 1.3 : widget.lines,
          fontWeight: heading ? FontWeight.w700 : FontWeight.w400,
          fontFamily: block.kind == BlockKind.code
              ? 'monospace'
              : widget.serif
              ? (Platform.isAndroid ? 'serif' : 'Georgia')
              : null,
          fontFamilyFallback: block.kind == BlockKind.code
              ? const ['Consolas', 'Courier New']
              : null,
          color: scheme.onSurface,
        ),
      ),
    );
    return Semantics(
      header: heading,
      child: SelectionListener(
        selectionNotifier: _selection,
        child: switch (block.kind) {
          BlockKind.quote => Container(
            padding: const EdgeInsets.only(left: 14),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(color: scheme.outlineVariant, width: 3),
              ),
            ),
            child: text,
          ),
          BlockKind.code => Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: .06),
              borderRadius: BorderRadius.circular(8),
            ),
            child: text,
          ),
          BlockKind.item => Padding(
            padding: EdgeInsets.only(left: 12.0 + block.level * 18),
            child: text,
          ),
          _ => text,
        },
      ),
    );
  }

  Widget _picture(BuildContext context, double width) {
    final picture = widget.block.picture!;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final own = picture.width;
    // A small picture isn't blown up, except in a comic.
    final shown = own == null || widget.screen.book.comic
        ? width
        : math.min(width, own.toDouble());
    final image = Image(
      image: ResizeImage(
        BookImage(picture),
        width: (shown * ratio).ceil(),
        policy: ResizeImagePolicy.fit,
      ),
      fit: BoxFit.contain,
      width: shown,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const Padding(
        padding: EdgeInsets.all(12),
        child: Icon(Icons.broken_image_outlined),
      ),
    );
    return Semantics(
      image: true,
      label: tr('Picture'),
      child: GestureDetector(
        onTap: () => unawaited(_enlarge(context, picture)),
        child: Center(
          child: switch ((picture.width, picture.height)) {
            (final w?, final h?) when w > 0 && h > 0 => SizedBox(
              width: shown,
              height: shown * h / w,
              child: image,
            ),
            _ => image,
          },
        ),
      ),
    );
  }

  static Future<void> _enlarge(BuildContext context, Picture picture) =>
      showDialog<void>(
        context: context,
        builder: (context) => GestureDetector(
          onTap: () => Navigator.pop(context),
          child: InteractiveViewer(
            maxScale: 10,
            child: Center(child: Image(image: BookImage(picture))),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final block = widget.block;
    final comic = widget.screen.book.comic;
    return LayoutBuilder(
      builder: (context, constraints) {
        final left = comic ? 0.0 : Look.marginLeft.value;
        final right = comic ? 0.0 : Look.marginRight.value;
        final width = math.min(
          widget.width,
          math.max(80.0, constraints.maxWidth - left - right),
        );
        return Padding(
          padding: EdgeInsets.fromLTRB(
            left,
            block.kind == BlockKind.heading ? widget.size * 1.2 : 0,
            right,
            comic ? 4 : widget.size * (block.kind == BlockKind.item ? .35 : .7),
          ),
          child: Center(
            heightFactor: 1,
            child: SizedBox(
              width: width,
              child: switch (block.kind) {
                BlockKind.picture => _picture(context, width),
                BlockKind.rule => const Divider(height: 32),
                _ => switch (widget.reading) {
                  final reading? => ListenableBuilder(
                    listenable: reading,
                    builder: (context, _) => _text(scheme, reading.sentence),
                  ),
                  null => _text(scheme, ''),
                },
              },
            ),
          ),
        );
      },
    );
  }
}

/// The chapter and how much was read, with a slider through the book.
class _Progress extends StatefulWidget {
  const _Progress({
    required this.chapter,
    required this.percent,
    required this.at,
    required this.count,
    required this.comic,
    required this.onGo,
  });

  final String chapter;
  final int percent;
  final int at;
  final int count;
  final bool comic;
  final void Function(int block) onGo;

  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> {
  double? _dragged;

  @override
  Widget build(BuildContext context) {
    final last = math.max(1, widget.count - 1).toDouble();
    final small = TextStyle(
      fontSize: 11.5,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        // A slider takes all the height that it is given.
        child: SizedBox(
          height: 44,
          child: Row(
            children: [
              Flexible(
                child: Text.own(
                  widget.chapter,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: small,
                ),
              ),
              Expanded(
                flex: 2,
                child: Slider(
                  value: (_dragged ?? widget.at.toDouble()).clamp(0, last),
                  max: last,
                  semanticFormatterCallback: (value) =>
                      '${(value * 100 / last).round()} %',
                  onChanged: (value) => setState(() => _dragged = value),
                  onChangeEnd: (value) {
                    setState(() => _dragged = null);
                    widget.onGo(value.round());
                  },
                ),
              ),
              Text(
                widget.comic
                    ? '${widget.at + 1} / ${widget.count}'
                    : '${widget.percent} %',
                style: small,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The contents, the bookmarks and the highlights.
class _Places extends StatefulWidget {
  const _Places({required this.screen});

  final _BookScreenState screen;

  @override
  State<_Places> createState() => _PlacesState();
}

class _PlacesState extends State<_Places> {
  _BookScreenState get screen => widget.screen;

  void _go(int block) {
    Navigator.pop(context);
    screen._goTo(block);
  }

  Widget _none(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final notes = screen.notes, contents = screen.book.contents;
    final top = screen._top.value;
    var current = -1;
    for (final (index, entry) in contents.indexed) {
      if (entry.block <= top) current = index;
    }
    final ids = {for (final mark in notes.marks) mark.id}.toList();
    return Drawer(
      child: SafeArea(
        child: DefaultTabController(
          length: 3,
          initialIndex: contents.isEmpty && notes.places.isNotEmpty ? 1 : 0,
          child: Column(
            children: [
              TabBar(
                tabs: [
                  Tab(text: tr('Contents')),
                  Tab(text: tr('Bookmarks')),
                  Tab(text: tr('Highlights')),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    contents.isEmpty
                        ? _none('This book has no contents.')
                        : ListView.builder(
                            controller: ScrollController(
                              initialScrollOffset: math.max(
                                0,
                                (current - 4) * 48.0,
                              ),
                            ),
                            itemExtent: 48,
                            itemCount: contents.length,
                            itemBuilder: (context, index) {
                              final entry = contents[index];
                              return ListTile(
                                dense: true,
                                selected: index == current,
                                contentPadding: EdgeInsets.only(
                                  left: 16.0 + 14 * entry.level,
                                  right: 12,
                                ),
                                title: Text.own(
                                  entry.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => _go(entry.block),
                              );
                            },
                          ),
                    notes.places.isEmpty
                        ? _none('No bookmarks yet.')
                        : ListView.builder(
                            itemCount: notes.places.length,
                            itemBuilder: (context, index) {
                              final place = notes.places[index];
                              final chapter = screen.book.chapterAt(
                                place.block,
                              );
                              return ListTile(
                                dense: true,
                                title: Text.own(
                                  place.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: chapter.isEmpty
                                    ? null
                                    : Text.own(chapter, maxLines: 1),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 18,
                                      ),
                                      tooltip: tr('Rename'),
                                      onPressed: () async {
                                        await screen._renameBookmark(place);
                                        if (mounted) setState(() {});
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 18,
                                      ),
                                      tooltip: tr('Remove'),
                                      onPressed: () {
                                        setState(
                                          () => notes.places.remove(place),
                                        );
                                        screen
                                          .._changed()
                                          .._save();
                                      },
                                    ),
                                  ],
                                ),
                                onTap: () => _go(place.block),
                              );
                            },
                          ),
                    ids.isEmpty
                        ? _none(
                            'Select text in the book to highlight it or to add a note.',
                          )
                        : ListView.builder(
                            itemCount: ids.length,
                            itemBuilder: (context, index) {
                              final first = notes.marks.firstWhere(
                                (mark) => mark.id == ids[index],
                              );
                              return ListTile(
                                dense: true,
                                leading: Icon(
                                  first.note.isEmpty
                                      ? Icons.border_color_outlined
                                      : Icons.sticky_note_2_outlined,
                                  size: 18,
                                  color: Color(0xFF000000 | first.color),
                                ),
                                title: Text.own(
                                  screen._textOf(first.id),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: first.note.isEmpty
                                    ? null
                                    : Text.own(first.note, maxLines: 2),
                                onTap: () => _go(first.block),
                              );
                            },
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
