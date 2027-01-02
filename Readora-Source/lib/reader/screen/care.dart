part of '../../main.dart';

/// Memory, battery, safety of changes, and what other programs do to the open PDF.
extension _ScreenCare on _ReaderScreenState {
  // ---------------------------------------------------------------------------
  // Preferences
  // ---------------------------------------------------------------------------

  void _onPreferences() {
    if (!mounted) return;
    if (_prefs.hideContent != _contentHidden) {
      _contentHidden = _prefs.hideContent;
      unawaited(Device.hideContent(_contentHidden));
      if (_contentHidden) unawaited(_covers.clear().catchError((_) {}));
    }
    final effort = _prefs.effort;
    if (effort != _lastEffort) {
      _lastEffort = effort;
      if (effort == Effort.light) _letGoOfDocuments(but: documentId);
    }
    _update(() {});
    _planLook();
  }

  /// [time], or none when the device or the reader wants no animations.
  Duration _calmly(Duration time) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false
      ? Duration.zero
      : time;

  // ---------------------------------------------------------------------------
  // The place on the page
  // ---------------------------------------------------------------------------

  void _rememberPlace() {
    if (_restoring || _openingViewer || _paged) return;
    final size = controller.viewSize;
    // The viewer has moved already for another size, and this place would be wrong.
    if (_placeSize != null && _placeSize != size && _place != null) return;
    _placeSize = size;
    final top = controller.visibleRect.top;
    final pages = controller.layout.pageLayouts;
    final number = controller.pageNumber ?? page;
    if (number < 1 || number > pages.length) return;
    final rect = pages[number - 1];
    _place = (
      page: number,
      down: rect.height == 0 ? 0 : (top - rect.top) / rect.height,
    );
  }

  /// Keeps the same line at the top when the window gets another size.
  void _keepPlace(Size now, Size? before, PdfViewerController viewer) {
    final place = _place;
    _placeSize = now;
    if (before == null || place == null || _paged || !viewer.isReady) {
      return;
    }
    final pages = viewer.layout.pageLayouts;
    if (_openingViewer || place.page > pages.length) return;
    final rect = pages[place.page - 1];
    final away = viewer.visibleRect.top - (rect.top + rect.height * place.down);
    if (away.abs() < 1) return;
    viewer.value = viewer.value.clone()
      ..storage[13] += away * viewer.currentZoom;
    _place = place;
  }

  /// A picture of what is on screen now, to show it while the PDF opens the next time.
  Future<void> _keepPicture() async {
    final id = documentId;
    if (id == null ||
        !controller.isReady ||
        _openingViewer ||
        _asleep ||
        _password.isNotEmpty ||
        _prefs.hideContent ||
        (widget.lock?.enabled ?? false)) {
      return;
    }
    try {
      final box = _pageKey.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary || box.size.isEmpty) return;
      final ui.Image image = await box.toImage(
        pixelRatio: math.min(1, 1200 / box.size.longestSide),
      );
      await _covers.keepPlace(id, image);
    } catch (_) {
      // Only a picture less.
    }
  }

  /// Shown while the PDF opens: what was seen last, or a sign that it is being opened.
  Widget _loadingPage(BuildContext context, int read, int? total) {
    final id = documentId;
    final picture = id == null ? null : _covers.placeOf(id);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (picture != null)
          Image.file(
            picture,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        Align(
          alignment: picture == null
              ? Alignment.center
              : Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox.square(
                  dimension: 26,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => unawaited(closeDocument()),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  String _whyNotOpened(Object error) {
    final text = '$error'.toLowerCase();
    if (text.contains('errno = 2') || text.contains('no such file')) {
      return 'This PDF is no longer where it was. It may have been moved or deleted.';
    }
    if (error is PdfException || text.contains('format')) {
      return 'This PDF is damaged or not complete.\n'
          'If you have it from the internet, download it again. '
          'Readora can also try to repair a copy.';
    }
    return 'This PDF could not be opened.\n$error';
  }

  /// Writes what can still be read of a damaged PDF to a new one.
  Future<void> _repair() async {
    final path = localPath;
    if (path == null) return;
    final title = name.replaceFirst(
      RegExp(r'\.pdf$', caseSensitive: false),
      '',
    );
    var pages = 0;
    final saved = await _saveNewPdfs(
      [
        (
          name: '$title repaired',
          write: (target) async => pages = await repairPdf(path, target),
        ),
      ],
      doing: 'Repairing a copy of "$name"…',
      source: sourceUri,
      digest: sourceDigest,
    );
    if (saved && pages > 0) {
      notice(
        'The repaired copy has $pages pages. It is in the library.',
        kind: ReadoraNotificationKind.success,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Memory and battery
  // ---------------------------------------------------------------------------

  void _freeMemory() {
    _letGoOfDocuments(but: documentId);
    _memoryTimer?.cancel();
    _memoryTimer = Timer(const Duration(minutes: 5), () {
      if (mounted) _update(() => _memoryLow = false);
    });
    if (mounted) _update(() => _memoryLow = true);
  }

  /// Nobody sees the app. After half a minute the pages go too.
  void _rest() {
    _covers.resting = true;
    if (_autoScrolling) _update(() => _autoScrolling = false);
    _sleepTimer?.cancel();
    _sleepTimer = Timer(const Duration(seconds: 30), () {
      if (!mounted || _openingViewer) return;
      _letGoOfDocuments(but: documentId);
      _update(() => _asleep = true);
    });
  }

  void _wake() {
    _covers.resting = false;
    _sleepTimer?.cancel();
    if (_asleep && mounted) _update(() => _asleep = false);
  }

  PdfDocumentRefFile _fileRef(String path) => PdfDocumentRefFile(
    path,
    passwordProvider: _passwordProvider(),
    // A PDF that was written anew has to be read again, also while the old viewer still has it.
    key: PdfDocumentRefKey(path, [_fileRevisions[path] ?? 0]),
  );

  void _newFileRevision(String path) {
    _fileRevisions[path] = (_fileRevisions[path] ?? 0) + 1;
    _staleFiles.remove(path);
    final kept = _sessions.where((s) => s.localPath == path).firstOrNull;
    if (kept != null) _letGoOfDocument(kept.id);
  }

  /// Keeps the open PDF ready for when its tab is chosen again. In light mode none is kept.
  void _keepDocuments() {
    final id = documentId;
    final path = localPath;
    final effort = _prefs.effort;
    if (effort == Effort.light || id == null || path == null) return;
    _letGoOfDocument(id);
    final release = _fileRef(path).resolveListenable().addListener(() {});
    _keptDocuments[id] = (release: release, used: DateTime.now());
    while (_keptDocuments.length > effort.openTabs) {
      _letGoOfDocument(_keptDocuments.keys.first);
    }
    _keepTimer ??= Timer.periodic(const Duration(minutes: 5), (_) {
      final now = DateTime.now();
      for (final MapEntry(key: id, value: kept)
          in _keptDocuments.entries.toList()) {
        if (id != documentId &&
            now.difference(kept.used) > _prefs.effort.tabRest) {
          _letGoOfDocument(id);
        }
      }
    });
  }

  void _letGoOfDocument(String id) => _keptDocuments.remove(id)?.release();

  void _letGoOfDocuments({String? but}) {
    for (final id in _keptDocuments.keys.toList()) {
      if (id != but) _letGoOfDocument(id);
    }
  }

  Future<void> _showStorage() => showStorage(
    context,
    clear: () async {
      try {
        await _covers.clear();
        await const AndroidDocuments().clearCopies();
      } catch (_) {
        // What is left is shown.
      }
    },
  );

  // ---------------------------------------------------------------------------
  // Work that isn't saved, and undo after closing
  // ---------------------------------------------------------------------------

  /// Takes up what was left when the PDF was last open. [loaded] are its bookmarks.
  void _takeUpWork(List<PdfOutlineNode> loaded) {
    final work = _work;
    _work = null;
    if (work == null) return;
    final pending = work.hasPendingChanges;
    if (sameBookmarks(work.saved, loaded)) {
      _savedTree = work.saved;
      _bookmarkUndoStack
        ..clear()
        ..addAll(work.undo);
      _bookmarkRedoStack
        ..clear()
        ..addAll(work.redo);
      _showBookmarks(work.tree, {..._bookmarkOverrides, ...work.pages});
    } else if (work.hasPendingBookmarks) {
      notice(
        'The bookmarks of this PDF were changed elsewhere, so your last unsaved bookmark changes could not be added.',
        kind: ReadoraNotificationKind.warning,
      );
    }
    _marks = [
      ..._marks,
      for (final mark in work.added)
        if (!_marks.any(mark.isSame)) mark,
    ];
    _removedMarks = [..._removedMarks, ...work.removed];
    if (pending) {
      notice(
        'Your changes that were not saved last time are back.',
        kind: ReadoraNotificationKind.info,
      );
    }
  }

  /// Keeps the changes and the steps for undo in the database.
  Future<void> _writeWork() async {
    _workTimer?.cancel();
    final id = documentId;
    final saved = _savedTree;
    // Before the bookmarks are loaded there is nothing new, and the old work has to stay.
    if (id == null || saved == null || _work != null) return;
    final work = WorkJournal(
      saved: saved,
      tree: _bookmarkTree,
      pages: Map.of(_bookmarkOverrides),
      undo: List.of(_bookmarkUndoStack),
      redo: List.of(_bookmarkRedoStack),
      added: [
        for (final mark in _marks)
          if (!mark.stored) mark,
      ],
      removed: List.of(_removedMarks),
      saves: _saves,
    );
    final key = WorkJournal.settingKey(id);
    try {
      if (work.isEmpty) {
        await database.removeSetting(key);
      } else {
        await database.setSetting(key, await work.encode());
      }
    } catch (_) {
      // The changes are still in memory, and the next change tries again.
    }
  }

  /// Forgets the changes that the reader doesn't want to save.
  Future<void> _dropWork() async {
    _workTimer?.cancel();
    final id = documentId;
    if (id == null) return;
    _savedTree = null;
    try {
      await database.removeSetting(WorkJournal.settingKey(id));
      await database.clearBookmarkOverrides(id);
    } catch (_) {
      // They then come back with the next opening.
    }
  }

  // ---------------------------------------------------------------------------
  // Saving
  // ---------------------------------------------------------------------------

  static final _inUse = RegExp(r'errno = (32|33)\b');
  bool _isInUse(String text) => _inUse.hasMatch(text);

  /// Runs [save], and again for some seconds while another program uses the PDF.
  Future<T> _whenFree<T>(
    Future<T> Function() save, {
    required bool quiet,
  }) async {
    for (var tries = 1; ; tries++) {
      try {
        return await save();
      } catch (error) {
        if (tries > (quiet ? 5 : 3) || !_isInUse('$error')) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 400 * tries));
      }
    }
  }

  Future<void> _warnOfSpace(String path) async {
    if (_warnedOfSpace) return;
    final free = await Device.freeSpace(path);
    if (free == null || free > 100 << 20 || _warnedOfSpace || !mounted) return;
    _warnedOfSpace = true;
    notice(
      'Only ${_sizeText(free)} are free here. Make some space, or saving may fail soon.',
      kind: ReadoraNotificationKind.warning,
    );
  }

  void _showSaved() {
    if (!mounted) return;
    _savedSign.value = true;
    _savedSignTimer?.cancel();
    _savedSignTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) _savedSign.value = false;
    });
  }

  /// Each save adds a little to the PDF. After many of them it can be written without the old parts.
  void _offerTidy() {
    if (_saves == 0 || _saves % 150 != 0 || _password.isNotEmpty) return;
    notice(
      '"$name" was saved $_saves times and has old parts in it. Readora can tidy it.',
      actionLabel: 'Tidy',
      onAction: () => unawaited(_tidyPdf()),
    );
  }

  Future<void> _tidyPdf() async {
    if (!await _readyForFile() || !mounted) return;
    await _settleSaves();
    final path = localPath;
    if (path == null || hasPendingBookmarkEdits) {
      notice('Save your changes first.');
      return;
    }
    if (_password.isNotEmpty) {
      notice('A PDF with a password cannot be tidied.');
      return;
    }
    var size = (before: 0, after: 0);
    final done = await _rewrite(
      doing: 'Tidying "$name"…',
      write: (target) async => size = await tidyPdf(path, target),
      done: 'The PDF is tidy.',
    );
    if (!done) return;
    _saves = 0;
    unawaited(_writeWork());
    notice(
      size.after < size.before
          ? 'The PDF is ${_sizeText(size.before - size.after)} smaller now.'
          : 'There was nothing to tidy.',
    );
  }

  /// Windows asks this before it shuts down, and waits a few seconds.
  void _listenToWindow() {
    if (!Platform.isWindows) return;
    const MethodChannel('app.readora/window')
        .setMethodCallHandler((call) async {
          if (call.method != 'saveNow' || !mounted) return null;
          await _writeWork();
          await _settleSaves();
          await _persistState();
          await _persistMarkup();
          return true;
        });
  }

  /// Loads the PDF again when another program changed it.
  Future<void> _lookForChanges() async {
    final path = localPath;
    final known = sourceDigest;
    if (_lookingForChanges ||
        path == null ||
        known == null ||
        busy ||
        _saving != null ||
        _openingViewer) {
      return;
    }
    _lookingForChanges = true;
    try {
      final source = sourceUri;
      final now = source != null
          ? await const AndroidDocuments().fingerprint(source)
          : await File(path).exists()
          ? await fingerprint(path)
          : '';
      if (!mounted ||
          now.isEmpty ||
          now == known ||
          path != localPath ||
          known != sourceDigest ||
          busy ||
          _saving != null) {
        return;
      }
      if (hasPendingBookmarkEdits) {
        notice(
          'Another program changed "$name". Your unsaved changes are kept. Use Save Copy, or load the PDF again without them.',
          kind: ReadoraNotificationKind.warning,
          actionLabel: 'Load again',
          onAction: () => unawaited(_loadAgain(dropChanges: true)),
        );
        return;
      }
      await _loadAgain();
    } catch (_) {
      // It can't be read now. Saving says so when it matters.
    } finally {
      _lookingForChanges = false;
    }
  }

  Future<void> _loadAgain({bool dropChanges = false}) async {
    final id = documentId;
    final source = sourceUri;
    var path = localPath;
    if (path == null || busy) return;
    final String digest;
    if (source != null) {
      final staged = await const AndroidDocuments().materialize(source);
      path = staged.path;
      digest = staged.digest;
    } else {
      digest = await fingerprint(path);
    }
    if (!mounted || documentId != id) return;
    if (dropChanges) await _dropWork();
    _update(() {
      localPath = path;
      sourceDigest = digest;
      if (dropChanges) {
        _pendingDestinationEdits.clear();
        _bookmarkOverrides = {};
        _clearPendingOutlineReorg();
      }
      _marks = [];
      _removedMarks = [];
      _reloadViewer();
    });
    notice(
      'Another program changed this PDF, so it was loaded again.',
      kind: ReadoraNotificationKind.info,
    );
  }

  // ---------------------------------------------------------------------------
  // Links
  // ---------------------------------------------------------------------------

  /// Shows all that a report would hold, before anything leaves the device.
  Future<void> _showReport() async {
    final text = TextEditingController(text: Problems.instance.report());
    await showDialog<void>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('Report a problem'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Nothing is sent from here. Read the report, change what you like, copy it, '
                'and paste it into a new issue on GitHub. Everyone can read issues.',
                style: TextStyle(fontSize: 12.5),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: TextField(
                  controller: text,
                  maxLines: null,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Problems.instance.clear();
              Navigator.pop(context);
            },
            child: const Text('Clear'),
          ),
          TextButton(
            onPressed: () => unawaited(
              _openLink(
                Uri.parse('https://github.com/$kUpdateRepo/issues/new'),
              ),
            ),
            child: const Text('Open GitHub'),
          ),
          FilledButton(
            onPressed: () {
              unawaited(Clipboard.setData(ClipboardData(text: text.text)));
              notice('Report copied.', kind: ReadoraNotificationKind.success);
            },
            child: const Text('Copy'),
          ),
        ],
      ),
    );
  }

  Future<void> _openLink(Uri link) async {
    if (!const {'http', 'https', 'mailto'}.contains(link.scheme)) {
      notice(
        'Readora opens only web and mail links. This one is "${link.scheme}".',
        kind: ReadoraNotificationKind.warning,
      );
      return;
    }
    if (_prefs.askLinks) {
      final open = await showDialog<bool>(
        context: context,
        builder: (context) => GlassDialog(
          title: const Text('Open this link?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                '$link',
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
              const SizedBox(height: 10),
              const Text(
                'It comes from the document and opens outside Readora.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  unawaited(Clipboard.setData(ClipboardData(text: '$link'))),
              child: const Text('Copy'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Open'),
            ),
          ],
        ),
      );
      if (open != true) return;
    }
    if (!await Device.openLink(link)) {
      notice('The link could not be opened.');
    }
  }
}
