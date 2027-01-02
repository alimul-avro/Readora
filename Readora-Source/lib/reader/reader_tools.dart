part of '../main.dart';

/// Colors for bookmarks that can be read on light and dark panels.
const _bookmarkColors = {
  0xE5484D: 'Red',
  0xF2811D: 'Orange',
  0xC9A100: 'Yellow',
  0x2F9E58: 'Green',
  0x2E86DE: 'Blue',
  0x9B5DE5: 'Purple',
};

typedef _NewPdf = ({String name, Future<void> Function(String target) write});

/// Tools of the reader that stand on their own: colors, pages, forms, text, voice and more.
extension _ReaderTools on _ReaderScreenState {
  /// Saves what is open and waits for the viewer. False when there is nothing to work with.
  Future<bool> _ready() async {
    if (!hasDocument || busy) return false;
    final id = documentId;
    await _settleSaves();
    for (var tries = 0; tries < 100; tries++) {
      if (!mounted || documentId != id) return false;
      if (controller.isReady && !_openingViewer) return !busy;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return false;
  }

  /// Like [_ready], for what reads or changes the file itself.
  Future<bool> _readyForFile() async {
    if (!await _ready()) return false;
    if (localPath == null || sourceDigest == null) {
      notice('This works only with a PDF that is stored as a file.');
      return false;
    }
    if (hasPendingBookmarkEdits) {
      notice('Save your changes first.');
      return false;
    }
    return true;
  }

  String _problem(Object error) => switch (error) {
    RemoteError() => _workerMessage(error),
    UnsupportedError(:final message?) => message,
    StateError(:final message) => message,
    FileSystemException(:final message) => message,
    _ => '$error',
  };

  /// Puts one change into this PDF right away and shows the result.
  Future<bool> _changeNow(
    PdfChange change, {
    required String doing,
    required String done,
    VoidCallback? onSaved,
  }) async {
    if (_activeReadOnly || !(Platform.isWindows || sourceUri != null)) {
      notice('This PDF cannot be changed where it is.');
      return false;
    }
    final progress = _notifications.notify(
      message: doing,
      kind: ReadoraNotificationKind.progress,
    );
    _update(() => busy = true);
    try {
      final digest = Platform.isAndroid
          ? await _appendOnAndroid([change])
          : await appendToPdf(localPath!, sourceDigest!, [
              change,
            ], password: _password);
      if (!mounted) return true;
      _update(() {
        sourceDigest = digest;
        _reloadViewer();
        onSaved?.call();
      });
      notice(done, kind: ReadoraNotificationKind.success);
      return true;
    } catch (error) {
      notice(
        'The PDF was not changed: ${_problem(error)}',
        kind: ReadoraNotificationKind.error,
      );
      return false;
    } finally {
      _notifications.dismissById(progress);
      if (mounted) _update(() => busy = false);
    }
  }

  /// Writes new PDFs to a folder, or to the places chosen on Android. Never over another file.
  /// Returns whether all of them were saved.
  Future<bool> _saveNewPdfs(
    List<_NewPdf> files, {
    required String doing,
    Uri? source,
    String? digest,
    String note = '',
  }) async {
    String? folder;
    if (Platform.isWindows) {
      final Uri? chosen;
      try {
        chosen = await FilePicker.pickDirectory(
          dialogTitle: 'Choose a folder for the new PDF',
        );
      } catch (error) {
        notice('Could not select a folder: $error');
        return false;
      }
      if (chosen == null || chosen.scheme != 'file') return false;
      folder = chosen.toFilePath();
    } else if (source == null || digest == null) {
      notice('This works only with a PDF that is stored as a file.');
      return false;
    }
    if (!mounted || busy) return false;
    final progress = _notifications.notify(
      message: doing,
      kind: ReadoraNotificationKind.progress,
    );
    _update(() => busy = true);
    final saved = <({String id, String name})>[];
    Object? problem;
    try {
      for (final file in files) {
        final name = file.name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
        if (folder != null) {
          var path = '$folder${Platform.pathSeparator}$name.pdf';
          for (var i = 2; await File(path).exists(); i++) {
            path = '$folder${Platform.pathSeparator}$name ($i).pdf';
          }
          await file.write(path);
          if (!await File(path).exists()) continue;
          saved.add((
            id: Uri.file(path).toString(),
            name: path.split(RegExp(r'[/\\]')).last,
          ));
        } else {
          final staged =
              '${Directory.systemTemp.path}/readora-staged-${DateTime.now().microsecondsSinceEpoch}.pdf';
          try {
            await file.write(staged);
            if (!await File(staged).exists()) continue;
            final result = await const AndroidDocuments().saveAs(
              source: source!,
              sourceDigest: digest!,
              name: '$name.pdf',
              path: staged,
            );
            if (result == null) break;
            saved.add((id: result.uri.toString(), name: result.name));
          } finally {
            await _deleteStaged(staged);
          }
        }
      }
      for (final file in saved) {
        await database.ensureDocument(file.id, file.name);
      }
    } catch (error) {
      problem = error;
    } finally {
      _notifications.dismissById(progress);
      if (mounted) _update(() => busy = false);
    }
    if (!mounted) return false;
    if (saved.isNotEmpty) await refreshLibrary();
    if (problem != null) {
      notice(
        'The new PDF could not be made: ${_problem(problem)}',
        kind: ReadoraNotificationKind.error,
      );
    } else if (saved.isNotEmpty) {
      notice(
        '${saved.length == 1 ? 'Saved "${saved.single.name}".' : '${saved.length} new PDFs saved.'}$note',
        kind: ReadoraNotificationKind.success,
        actionLabel: 'Open',
        onAction: () => unawaited(openFromLibrary(saved.first.id)),
      );
    }
    return problem == null && saved.length == files.length;
  }

  String get _baseName =>
      name.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');

  // Colors ------------------------------------------------------------------

  Future<void> _colorBookmarks(String id) async {
    final ids = _selectedBookmarkIds.contains(id) ? _selectedBookmarkIds : {id};
    int? current;
    void look(List<BookmarkNode> nodes) {
      for (final node in nodes) {
        if (node.id == id) current = node.color;
        look(node.children);
      }
    }

    look(_bookmarkTree);
    final choice = await showColorChoice(
      context,
      title: ids.length == 1
          ? 'Color of the bookmark'
          : 'Color of ${ids.length} bookmarks',
      colors: _bookmarkColors,
      current: current,
      usual: 'No color',
    );
    if (choice == null || !mounted) return;
    try {
      await _ensureEditable();
    } catch (error) {
      notice('${_problem(error)} Nothing was changed.');
      return;
    }
    if (!mounted) return;
    List<BookmarkNode> paint(List<BookmarkNode> nodes) => [
      for (final node in nodes)
        (ids.contains(node.id) ? node.withColor(choice.color) : node).copyWith(
          children: paint(node.children),
        ),
    ];
    _recordBookmarkUndo();
    _update(() => _showBookmarks(paint(_bookmarkTree), _bookmarkOverrides));
    _scheduleAutoSave();
  }

  /// The viewer doesn't tell the colors of bookmarks, so they come a moment later.
  void _fillBookmarkColors(List<Object?> colors) {
    final saved = _savedTree;
    if (saved == null) return;
    final byId = colorsById(saved, colors);
    if (byId.isEmpty) return;
    _savedTree = withColors(saved, byId);
    _bookmarkTree = withColors(_bookmarkTree, byId);
    for (final stack in [_bookmarkUndoStack, _bookmarkRedoStack]) {
      for (final (index, entry) in stack.indexed.toList()) {
        stack[index] = BookmarkHistoryEntry(
          tree: withColors(entry.tree, byId),
          bookmarkOverrides: entry.bookmarkOverrides,
        );
      }
    }
  }

  Future<void> _chooseHighlightColor() async {
    final choice = await showColorChoice(
      context,
      title: 'Color of new highlights',
      colors: highlightColors,
      current: _highlightColor,
    );
    final color = choice?.color;
    if (color == null || !mounted) return;
    _update(() => _highlightColor = color);
    await database.setSetting('highlight_color', '$color').catchError((_) {});
    if (mounted && controller.textSelectionDelegate.hasSelectedText) {
      await _markSelection(MarkKind.highlight);
    }
  }

  Future<void> _changeMarkColor(TextMark mark) async {
    final choice = await showColorChoice(
      context,
      title: 'Color',
      colors: mark.kind == MarkKind.underline
          ? _bookmarkColors
          : highlightColors,
      current: mark.color,
    );
    final color = choice?.color;
    if (color == null || color == mark.color || !mounted) return;
    _removeMarks([mark]);
    await _addMarks([
      TextMark(
        page: mark.page,
        kind: mark.kind,
        rects: mark.rects,
        text: mark.text,
        color: color,
        name: TextMark.newName(),
      ),
    ]);
  }

  /// A highlight in a PDF has no text of its own. This gives each the text that it covers.
  Future<List<TextMark>> _marksWithText() async {
    final pages = <int, PdfPageText?>{};
    final result = <TextMark>[];
    for (final mark in List<TextMark>.of(_marks)) {
      if (mark.text.isNotEmpty ||
          mark.kind == MarkKind.note ||
          mark.kind == MarkKind.drawing) {
        result.add(mark);
        continue;
      }
      if (!pages.containsKey(mark.page)) {
        try {
          pages[mark.page] = await controller.document.pages[mark.page - 1]
              .loadStructuredText(ensureLoaded: true);
        } catch (_) {
          pages[mark.page] = null;
        }
      }
      final text = pages[mark.page];
      result.add(
        text == null
            ? mark
            : TextMark(
                page: mark.page,
                kind: mark.kind,
                rects: mark.rects,
                text: textIn(text, mark.rects),
                color: mark.color,
                name: mark.name,
                object: mark.object,
                stored: mark.stored,
                shown: mark.shown,
              ),
      );
    }
    return result;
  }

  void _takePen() {
    if (!hasDocument) return;
    markupController.setActive(true);
    markupController.setTool(MarkupTool.pen);
  }

  // Bookmarks from a printed contents page -----------------------------------

  Future<void> _bookmarkContents() async {
    if (!await _ready()) return;
    final document = controller.document;
    final reading = revision;
    final pages = document.pages.length;
    final progress = _notifications.notify(
      message: 'Looking for the contents page…',
      kind: ReadoraNotificationKind.progress,
    );
    Future<List<PageRow>> rowsOf(int page) async => rowsOfPage(
      await document.pages[page - 1].loadStructuredText(ensureLoaded: true),
    );
    final contents = <ContentsLine>[];
    var after = 0;
    int? offset;
    try {
      for (var page = 1; page <= math.min(40, pages); page++) {
        final found = contentsOf(await rowsOf(page));
        if (!mounted || reading != revision) return;
        if (found.isEmpty && contents.isNotEmpty) break;
        if (found.isEmpty) continue;
        contents.addAll(found);
        after = page + 1;
      }
      if (contents.isNotEmpty) {
        offset = await findPageOffset(contents, after, pages, rowsOf);
      }
    } catch (_) {
      notice('The text of this PDF could not be read.');
      return;
    } finally {
      _notifications.dismissById(progress);
    }
    if (!mounted || reading != revision) return;
    if (contents.isEmpty) {
      notice('No contents page with page numbers was found.');
      return;
    }
    if (offset == null) {
      final line = contents.first;
      final typed = await askText(
        'Which page of the PDF is "${line.title}"? The contents page says ${line.number}.',
        initial: '${line.number}',
      );
      final page = int.tryParse(typed ?? '');
      if (page == null || !mounted) return;
      offset = page - line.number;
    }
    final entries = contentsToBookmarks(contents, offset, pages);
    if (entries.isEmpty) {
      notice('The pages of the contents page are not in this PDF.');
      return;
    }
    await _offerBookmarks(entries);
  }

  // Pages and files ----------------------------------------------------------

  Future<void> _organizePages() async {
    if (!await _readyForFile() || !mounted) return;
    final document = controller.document;
    final choice = await showOrganizePages(context, document, page);
    if (choice == null || !mounted || !await _readyForFile()) return;
    if (choice.extract case final pages?) {
      await _extract([pages]);
      return;
    }
    final change = choice.change!;
    final sizes = [
      for (final page in controller.document.pages) (page.width, page.height),
    ];
    final place = {
      for (final (index, page) in change.order.indexed) page + 1: index + 1,
    };
    final current = page;
    final id = documentId;
    final saved = await _changeNow(
      change,
      doing: 'Changing the pages…',
      done: 'The pages were changed.',
      onSaved: () {
        final shapes = [
          for (final shape in markupController.allShapes)
            if (place[shape.page] case final to?)
              shape
                  .turned(
                    (change.turns[shape.page - 1] ?? 0) ~/ 90,
                    sizes[shape.page - 1].$1,
                    sizes[shape.page - 1].$2,
                  )
                  .copyWith(page: to),
        ];
        final crop = _crop;
        _clearPendingOutlineReorg();
        _crop = crop;
        outline = [];
        _bookmarkOverrides = {};
        _pendingDestinationEdits.clear();
        history = ReadingHistory();
        markupController.loadShapes(shapes);
        var near = current;
        while (near > 1 && place[near] == null) {
          near--;
        }
        page = place[near] ?? 1;
        _pendingRestore = ReadingDestination(page: page, x: 0, y: 0, zoom: 1);
        _snapshotCurrentIntoSession();
      },
    );
    if (!saved) return;
    await _persistMarkup();
    if (id != null) await _covers.remove(id);
  }

  Future<void> _extract(List<List<int>> parts) async {
    final path = localPath!, password = _password, base = _baseName;
    String label(List<int> pages) {
      final first = pages.first + 1, last = pages.last + 1;
      return pages.length == 1 ? 'page $first' : 'pages $first-$last';
    }

    await _saveNewPdfs(
      [
        for (final pages in parts)
          (
            name: '$base ${label(pages)}',
            write: (target) =>
                extractPdfPages(path, target, pages, password: password),
          ),
      ],
      doing: 'Making the new PDF…',
      source: sourceUri,
      digest: sourceDigest,
      note: password.isEmpty ? '' : ' It has no password.',
    );
  }

  Future<void> _splitPdf() async {
    if (!await _readyForFile() || !mounted) return;
    var nodes = _bookmarkTree;
    while (nodes.length == 1 && nodes.single.children.length > 1) {
      nodes = nodes.single.children;
    }
    final parts = await showSplit(context, count, [
      for (final page in nodes.map(_pageOfBookmark).nonNulls.toSet())
        if (page >= 1 && page <= count) page,
    ]);
    if (parts == null || !mounted || !await _readyForFile()) return;
    await _extract(parts);
  }

  Future<List<MergeItem>> _pickForMerge() async {
    try {
      if (Platform.isAndroid) {
        final picked = await const AndroidDocuments().openDocument();
        if (picked == null) return const [];
        final staged = await const AndroidDocuments().materialize(picked.uri);
        return [
          (
            name: picked.name,
            path: staged.path,
            password: _passwords[picked.uri.toString()] ?? '',
            uri: picked.uri,
            digest: staged.digest,
          ),
        ];
      }
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      return [
        for (final file in files)
          if (file.path case final path?)
            (
              name: file.name,
              path: path,
              password: _passwords[Uri.file(path).toString()] ?? '',
              uri: null,
              digest: null,
            ),
      ];
    } catch (error) {
      notice('This PDF could not be added: ${_problem(error)}');
      return const [];
    }
  }

  Future<void> _mergePdfs() async {
    if (hasDocument && !await _readyForFile()) return;
    if (!mounted) return;
    final items = await showMerge(
      context,
      start: [
        if (hasDocument)
          (
            name: name,
            path: localPath!,
            password: _password,
            uri: sourceUri,
            digest: sourceDigest,
          ),
      ],
      pick: _pickForMerge,
    );
    if (items == null || !mounted) return;
    final pdf = RegExp(r'\.pdf$', caseSensitive: false);
    final sources = [
      for (final item in items)
        (
          title: item.name.replaceFirst(pdf, ''),
          path: item.path,
          password: item.password,
        ),
    ];
    await _saveNewPdfs(
      [
        (
          name: '${sources.first.title} merged',
          write: (target) => mergePdfs(sources, target),
        ),
      ],
      doing: 'Merging ${sources.length} PDFs…',
      source: items.first.uri,
      digest: items.first.digest,
      note: sources.first.password.isEmpty
          ? ''
          : ' It has the password of the first one.',
    );
  }

  Future<void> _shrinkPdf() async {
    if (!await _readyForFile()) return;
    if (_password.isNotEmpty) {
      notice('A PDF with a password cannot be made smaller.');
      return;
    }
    final path = localPath!;
    final size = await File(path).length();
    // All of it has to fit into memory.
    final limit = Platform.isAndroid ? 120 : 400;
    if (!mounted) return;
    if (size > limit * 1024 * 1024) {
      notice('Only PDFs up to $limit MB can be made smaller on this device.');
      return;
    }
    final level = await showShrink(context, _sizeText(size));
    if (level == null || !mounted || !await _readyForFile()) return;
    ({int before, int after})? result;
    await _saveNewPdfs(
      [
        (
          name: '$_baseName smaller',
          write: (target) async =>
              result = await shrinkPdf(path, target, level),
        ),
      ],
      doing: 'Making the PDF smaller…',
      source: sourceUri,
      digest: sourceDigest,
    );
    final sizes = result;
    if (sizes == null) return;
    notice(
      sizes.after < sizes.before
          ? 'From ${_sizeText(sizes.before)} to ${_sizeText(sizes.after)}.'
          : 'This PDF cannot get any smaller that way.',
    );
  }

  String _sizeText(int bytes) => bytes < 1024 * 1024
      ? '${(bytes / 1024).ceil()} KB'
      : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

  // Forms --------------------------------------------------------------------

  FormEntry? _fieldAt(Offset position) {
    if (_form.isEmpty) return null;
    final hit = _pageAt(position);
    if (hit == null) return null;
    final x = hit.offset.x, y = hit.offset.y;
    for (final field in _form) {
      for (final (:page, rect: (left, bottom, right, top)) in field.places) {
        if (page == hit.page.pageNumber &&
            x >= left &&
            x <= right &&
            y >= bottom &&
            y <= top) {
          return field;
        }
      }
    }
    return null;
  }

  Future<void> _fillForm([String? first]) async {
    if (!await _readyForFile()) return;
    final List<FormEntry> fields;
    try {
      fields = await readForm(localPath!, password: _password);
      await checkEditable(localPath!, password: _password);
    } catch (error) {
      notice(_problem(error));
      return;
    }
    if (!mounted) return;
    if (fields.isEmpty) {
      notice('This PDF has no form to fill in.');
      return;
    }
    final values = await showForm(
      context,
      fields,
      first: fields.where((field) => field.name == first).firstOrNull,
    );
    if (values == null || values.isEmpty || !mounted) return;
    if (!await _readyForFile()) return;
    await _changeNow(
      FormChange(values),
      doing: 'Filling in the form…',
      done: 'The form was saved in the PDF.',
    );
  }

  // Text and voice -----------------------------------------------------------

  Future<void> _showTextView() async {
    if (!await _ready() || !mounted) return;
    final read = await showTextView(
      context,
      document: controller.document,
      title: name,
      page: page,
      size: _textSize,
      onSize: (size) {
        _textSize = size;
        unawaited(
          database.setSetting('text_view_size', '$size').catchError((_) {}),
        );
      },
    );
    if (read != null && mounted) await goTo(read);
  }

  Future<List<String>> _sentencesOfPage(int page) async {
    if (!controller.isReady || page > controller.document.pages.length) {
      return const [];
    }
    try {
      return sentencesOf(
        paragraphsOf(
          await controller.document.pages[page - 1].loadStructuredText(
            ensureLoaded: true,
          ),
        ),
      );
    } catch (_) {
      return const [];
    }
  }

  void _toggleReadAloud() {
    if (_readAloud != null) {
      _update(_stopReading);
      return;
    }
    if (!controller.isReady) return;
    final ReadAloud reading;
    try {
      reading = ReadAloud(
        pageCount: count,
        sentencesOfPage: _sentencesOfPage,
        rate: _readingRate,
        onPage: (page) => unawaited(goTo(page, record: false)),
        onProblem: notice,
      );
    } catch (error) {
      notice(_problem(error));
      return;
    }
    _update(() {
      _autoScrolling = false;
      _readAloud = reading;
    });
    unawaited(reading.start(page));
  }

  void _stopReading() {
    _readAloud?.dispose();
    _readAloud = null;
  }

  void _setReadingRate(double rate) {
    _readingRate = rate;
    unawaited(
      database.setSetting('read_aloud_rate', '$rate').catchError((_) {}),
    );
  }

  // Zoom and rotation lock, time left ----------------------------------------

  void _toggleViewLock() {
    _setViewLock(!_viewLocked);
    notice(
      _viewLocked
          ? 'Zoom and rotation are locked.'
          : 'Zoom and rotation are free again.',
    );
  }

  void _setViewLock(bool on) {
    if (on == _viewLocked) return;
    _update(() => _viewLocked = on);
    if (!Platform.isAndroid) return;
    unawaited(
      SystemChrome.setPreferredOrientations([
        if (on)
          if (MediaQuery.orientationOf(context) == Orientation.portrait)
            DeviceOrientation.portraitUp
          else ...[
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ],
      ]),
    );
  }

  /// Tells why nothing happens while the view is locked.
  bool _saysLocked() {
    if (_viewLocked) notice('Zoom and rotation are locked.');
    return _viewLocked;
  }

  /// Goes to a page at the same zoom and the same distance from its left edge.
  Future<void> _goToPageLocked(int target) async {
    final pages = controller.layout.pageLayouts;
    final shown = controller.visibleRect;
    final now =
        pages[((controller.pageNumber ?? page) - 1).clamp(0, pages.length - 1)];
    final next = pages[target - 1];
    await controller.goToPosition(
      documentOffset: Offset(next.left + shown.left - now.left, next.top),
      zoom: controller.currentZoom,
    );
  }

  int? _pageOfBookmark(BookmarkNode node) =>
      _bookmarkOverrides[node.id] ?? node.payload.dest?.pageNumber;

  /// Gives a screen reader the text of the page. Without one this does nothing.
  Future<void> _describePage(int number) async {
    if (!SemanticsBinding.instance.semanticsEnabled || !controller.isReady) {
      return;
    }
    final document = controller.document;
    try {
      final text = await document.pages[number - 1].loadStructuredText(
        ensureLoaded: true,
      );
      if (!mounted || page != number || controller.document != document) return;
      final plain = text.fullText.trim();
      _update(
        () => _spokenPage = plain.length > 6000
            ? plain.substring(0, 6000)
            : plain,
      );
    } catch (_) {
      if (mounted) _update(() => _spokenPage = '');
    }
  }

  void _pageTurned(int from, int to) {
    unawaited(_describePage(to));
    final time = _pageWatch.elapsed;
    _pageWatch
      ..reset()
      ..start();
    if (_openingViewer || _restoring) return;
    if ((to - from).abs() <= 2) {
      if (Look.turnSound.value) unawaited(Sounds.page());
      if (Look.turnVibration.value) unawaited(HapticFeedback.selectionClick());
    }
    if (to - from != 1) return;
    _pace.left(time);
    final seconds = _pace.seconds;
    if (seconds == null) return;
    unawaited(
      database
          .setSetting('reading_pace', seconds.toStringAsFixed(1))
          .catchError((_) {}),
    );
  }

  String? get _timeLeftText {
    if (!_showTimeLeft || count < 1) return null;
    final end = chapterEnd(_bookmarkTree, page, count, _pageOfBookmark);
    return end == null ? null : _pace.timeLeft(end - page);
  }

  void _toggleTimeLeft() {
    _update(() => _showTimeLeft = !_showTimeLeft);
    unawaited(
      database.setSetting('time_left', '$_showTimeLeft').catchError((_) {}),
    );
    if (_showTimeLeft && _timeLeftText == null) {
      notice(
        chapterEnd(_bookmarkTree, page, count, _pageOfBookmark) == null
            ? 'The time left needs bookmarks for the chapters.'
            : 'The time left shows after you have read a page.',
      );
    }
  }

  // Library and lock ---------------------------------------------------------

  Future<void> _searchLibrary() async {
    if (busy) return;
    await _settleSaves();
    if (!mounted) return;
    final found = await showLibrarySearch(context, [
      for (final row in libraryRows)
        if (row['missing'] != 1 && !isBook(row['name'] as String? ?? ''))
          if (Uri.tryParse(row['id'] as String? ?? '') case final uri?)
            if (uri.scheme == 'file' || uri.scheme == 'content')
              (
                id: uri.toString(),
                name: row['name'] as String? ?? 'Document',
                open: () async => uri.scheme == 'file'
                    ? uri.toFilePath()
                    : (await const AndroidDocuments().materialize(uri)).path,
                // Android keeps its copies until it needs the space.
                close: (_) {},
                password: _passwords[uri.toString()] ?? '',
              ),
    ]);
    if (found == null || !mounted) return;
    if (documentId != found.hit.id) {
      await openFromLibrary(found.hit.id, silentNotice: true);
    }
    if (documentId != found.hit.id || !await _ready()) return;
    if (page != found.hit.page) history.record(currentDestination());
    // At once: what is still loading would stop an animation.
    await restoreDestination(
      ReadingDestination(page: found.hit.page, x: 0, y: 0, zoom: 1),
    );
    if (!mounted) return;
    searchInput.text = found.query;
    _setSearchVisible(true);
    _showMatches(found.query, go: false);
  }

  Future<void> _showLockSettings() async {
    final lock = widget.lock;
    if (lock == null) return;
    var fingerprint = false;
    if (Platform.isAndroid) {
      try {
        fingerprint = await const AndroidDocuments().hasFingerprint();
      } catch (_) {
        // The PIN is enough.
      }
    }
    if (!mounted) return;
    final before = lock.enabled;
    try {
      await showAppLockSettings(context, lock, hasFingerprint: fingerprint);
    } catch (_) {
      notice('The lock could not be saved.');
      return;
    }
    if (lock.enabled != before) {
      notice(lock.enabled ? 'The lock is on.' : 'The lock is off.');
    }
  }

  void _lockApp() {
    final lock = widget.lock;
    if (lock == null) return;
    if (lock.enabled) {
      lock.lock();
    } else {
      unawaited(_showLockSettings());
    }
  }

  // Menu ---------------------------------------------------------------------

  List<ReaderMenuAction> _tools() {
    ReaderMenuAction action(
      String label,
      ReaderShortcutAction shortcut, {
      bool? checked,
    }) => ReaderMenuAction(
      label,
      () {
        _prefs.countTool(shortcut.name);
        _perform(shortcut);
      },
      checked: checked,
      shortcut: shortcut,
    );
    return [
      const ReaderMenuAction.heading('Reading'),
      action(
        'Two pages side by side',
        ReaderShortcutAction.toggleTwoPages,
        checked: _twoPages,
      ),
      action(
        'Crop white margins',
        ReaderShortcutAction.cropMargins,
        checked: _crop != null,
      ),
      action(
        'Lock zoom and rotation',
        ReaderShortcutAction.lockView,
        checked: _viewLocked,
      ),
      action(
        'Auto-scroll',
        ReaderShortcutAction.toggleAutoScroll,
        checked: _autoScrolling,
      ),
      action(
        'Read aloud',
        ReaderShortcutAction.readAloud,
        checked: _readAloud != null,
      ),
      action(
        'Time left in the chapter',
        ReaderShortcutAction.timeLeft,
        checked: _showTimeLeft,
      ),
      action(
        'Turn pages from side to side',
        ReaderShortcutAction.sideways,
        checked: Look.sideways.value,
      ),
      action(
        'One column after the other',
        ReaderShortcutAction.columnMode,
        checked: _byColumns,
      ),
      action('Text only…', ReaderShortcutAction.textView),
      action('One paragraph or word…', ReaderShortcutAction.focusReading),
      action('Skim through the pages…', ReaderShortcutAction.skimPages),
      action('Look and comfort…', ReaderShortcutAction.lookSettings),
      action('Profiles…', ReaderShortcutAction.profiles),
      action('Page thumbnails…', ReaderShortcutAction.showThumbnails),
      const ReaderMenuAction.heading('Highlights and notes'),
      action('Show all…', ReaderShortcutAction.showMarks),
      action('Add note here…', ReaderShortcutAction.addNote),
      action('Highlight color…', ReaderShortcutAction.highlightColor),
      action('Draw with the pen', ReaderShortcutAction.pen),
      action(
        'Put the drawings into the PDF',
        ReaderShortcutAction.embedDrawings,
      ),
      action('Export as text…', ReaderShortcutAction.exportMarks),
      const ReaderMenuAction.heading('Bookmarks'),
      action('Make from headings…', ReaderShortcutAction.bookmarkHeadings),
      action(
        'Make from the contents page…',
        ReaderShortcutAction.bookmarkContents,
      ),
      action('Check…', ReaderShortcutAction.checkBookmarks),
      action('Import…', ReaderShortcutAction.importBookmarks),
      action('Export…', ReaderShortcutAction.exportBookmarks),
      const ReaderMenuAction.heading('This PDF'),
      action('Fill in the form…', ReaderShortcutAction.fillForm),
      action('Organize pages…', ReaderShortcutAction.organizePages),
      action('Merge with others…', ReaderShortcutAction.mergePdfs),
      action('Split…', ReaderShortcutAction.splitPdf),
      action('Make smaller…', ReaderShortcutAction.shrinkPdf),
      action('Tidy', ReaderShortcutAction.tidyPdf),
      action(
        _password.isEmpty ? 'Protect with a password…' : 'Change the password…',
        ReaderShortcutAction.password,
      ),
      action('Print…', ReaderShortcutAction.print),
      const ReaderMenuAction.heading('Readora'),
      action('Search inside all PDFs…', ReaderShortcutAction.searchLibrary),
      action('Lock Readora', ReaderShortcutAction.lockApp),
    ];
  }

  /// Everything, also what has a button or only a key.
  List<ReaderMenuAction> _allTools() {
    final tools = [
      for (final tool in _tools())
        if (hasDocument || (tool.shortcut?.allowInLibrary ?? false)) tool,
    ];
    final listed = {for (final tool in tools) tool.shortcut};
    // These need something that is selected, or close this list.
    const without = {
      ReaderShortcutAction.escape,
      ReaderShortcutAction.allTools,
      ReaderShortcutAction.cutBookmark,
      ReaderShortcutAction.pasteBookmark,
      ReaderShortcutAction.deleteSelectedMarkup,
      ReaderShortcutAction.highlight,
      ReaderShortcutAction.underline,
      ReaderShortcutAction.nextMatch,
      ReaderShortcutAction.previousMatch,
    };
    return [
      ...tools,
      for (final group in ShortcutGroup.values) ...[
        ReaderMenuAction.heading(group.label),
        for (final shortcut in ReaderShortcutAction.values)
          if (shortcut.group == group &&
              !listed.contains(shortcut) &&
              !without.contains(shortcut) &&
              (hasDocument || shortcut.allowInLibrary))
            ReaderMenuAction(shortcut.label, () {
              _prefs.countTool(shortcut.name);
              _perform(shortcut);
            }, shortcut: shortcut),
      ],
      if (hasDocument) ...[
        const ReaderMenuAction.heading('Toolbar'),
        for (final (dock, label) in const [
          (ToolbarDock.top, 'Toolbar at the top'),
          (ToolbarDock.bottom, 'Toolbar at the bottom'),
          (ToolbarDock.left, 'Toolbar on the left'),
          (ToolbarDock.right, 'Toolbar on the right'),
          (ToolbarDock.floating, 'Floating toolbar'),
        ])
          ReaderMenuAction(
            label,
            () => unawaited(_setLayout(layout.copyWith(toolbarDock: dock))),
            checked: layout.toolbarDock == dock,
          ),
        ReaderMenuAction(
          'Hide the toolbar when it is not used…',
          () => unawaited(_showAutoHideSettingsDialog()),
          checked: toolbarVisibility.autoHideEnabled,
        ),
        ReaderMenuAction(
          'Hide the bookmarks when they are not used…',
          () => unawaited(_showBookmarkAutoHideSettingsDialog()),
          checked: bookmarkAutoHide.autoHideEnabled,
        ),
        ReaderMenuAction(
          'Reduce transparency',
          () => unawaited(
            _setGlass(
              glassMode == GlassMode.blur ? GlassMode.solid : GlassMode.blur,
            ),
          ),
          checked: glassMode == GlassMode.solid,
        ),
      ],
    ];
  }

  /// The tools for the short menu: those used most, and some good ones in the beginning.
  List<ReaderMenuAction> _favoriteTools() {
    final use = _prefs.toolUse;
    final tools = {for (final tool in _tools()) ?tool.shortcut: tool};
    final used = [
      for (final shortcut in tools.keys)
        if ((use[shortcut.name] ?? 0) > 0) shortcut,
    ]..sort((a, b) => use[b.name]!.compareTo(use[a.name]!));
    return {
      ...used.take(6),
      ReaderShortcutAction.showMarks,
      ReaderShortcutAction.addNote,
      ReaderShortcutAction.toggleTwoPages,
      ReaderShortcutAction.showThumbnails,
      ReaderShortcutAction.readAloud,
      ReaderShortcutAction.organizePages,
    }.take(6).map((shortcut) => tools[shortcut]!).toList();
  }

  Future<void> _showAllTools() async {
    toolbarVisibility.setDialogOpen(true);
    try {
      await showAllTools(context, _allTools(), keys: !Platform.isAndroid);
    } finally {
      toolbarVisibility.setDialogOpen(false);
    }
  }
}
