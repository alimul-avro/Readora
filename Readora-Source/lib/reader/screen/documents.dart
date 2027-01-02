part of '../../main.dart';

/// Opening and closing PDFs, tabs and the library.
extension _ScreenDocuments on _ReaderScreenState {
  Future<void> _initLibraryAndRestore() async {
    await refreshLibrary();
    _activationSub ??= _activationService.onDocumentsOpened.listen(
      (docs) => unawaited(_handleActivatedDocuments(docs, warmStart: true)),
    );
    final platformInitial = await _activationService.startAndConsumeInitial();
    final cliInitial = widget.initialLaunch?.documents ?? const [];
    final incoming = <ActivatedDocument>[...cliInitial, ...platformInitial];

    if (incoming.isNotEmpty) {
      await _handleActivatedDocuments(incoming, warmStart: false);
      return;
    }

    // Do not auto-restore all tabs in a secondary explicit --new-window spawn.
    if (widget.initialLaunch?.newWindow == true) return;
    await _restoreWorkspaceTabsOrLastDocument();
    if (!hasDocument && !_settled.isCompleted) _settled.complete();
  }

  /// The copy of a document that Readora works with. The first time, a heavy PDF takes some seconds.
  Future<AndroidStagedDocument> _staged(Uri uri) async {
    String? progress;
    final patience = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      progress = _notifications.notify(
        message: 'Getting the file ready…',
        kind: ReadoraNotificationKind.progress,
      );
    });
    try {
      return await const AndroidDocuments().materialize(uri);
    } finally {
      patience.cancel();
      if (progress case final id?) _notifications.dismissById(id);
    }
  }

  Future<void> _handleActivatedDocuments(
    List<ActivatedDocument> docs, {
    required bool warmStart,
  }) async {
    if (docs.isEmpty || !mounted) return;
    if (warmStart && Platform.isWindows) {
      try {
        await windowManager.show();
        await windowManager.focus();
      } catch (_) {}
    }

    for (final doc in docs) {
      if (!mounted) return;
      // In Window Mode on Windows, route additional PDFs to genuine separate
      // native windows once this window already holds an active document.
      if (Platform.isWindows &&
          !doc.isContentUri &&
          _workspaceMode == WorkspaceMode.windows &&
          hasDocument) {
        final targetId = Uri.file(doc.uriOrPath).toString();
        if (documentId != targetId) {
          await _spawnNativeWindowForPath(doc.uriOrPath);
          continue;
        }
      }

      if (doc.isContentUri) {
        final uri = Uri.tryParse(doc.uriOrPath);
        if (uri == null) continue;
        try {
          _update(() => busy = true);
          await const AndroidDocuments().persistRead(uri);
          final staged = await _staged(uri);
          await _applyDocument(
            uri: uri,
            path: staged.path,
            knownDigest: staged.digest,
            fileSizeBytes: staged.length,
            readOnly: !staged.writable,
            name: doc.displayName ?? _libraryName(uri.toString()),
          );
        } catch (error) {
          notice(
            'Unable to open incoming PDF: $error',
            kind: ReadoraNotificationKind.error,
          );
        } finally {
          if (mounted) _update(() => busy = false);
        }
      } else {
        final file = File(doc.uriOrPath);
        if (!await file.exists()) {
          notice(
            'PDF not found: ${doc.uriOrPath}',
            kind: ReadoraNotificationKind.error,
          );
          continue;
        }
        await _applyDocument(
          path: file.path,
          name: doc.displayName ?? file.path.split(RegExp(r'[/\\]')).last,
        );
      }
    }
  }

  Future<void> _restoreWorkspaceTabsOrLastDocument() async {
    if (hasDocument || !mounted) return;
    // Only the tab in front is loaded, not each tab on the way to it.
    _restoringTabs = true;
    try {
      await _restoreWorkspaceTabs();
    } finally {
      _restoringTabs = false;
      if (mounted) _update(() {});
    }
  }

  Future<void> _restoreWorkspaceTabs() async {
    try {
      final savedTabs = await database.loadWorkspaceTabs();
      if (savedTabs.isNotEmpty) {
        int? targetActiveIdx;
        for (final tab in savedTabs) {
          if (!mounted) return;
          final uri = Uri.tryParse(tab.documentId);
          if (uri == null) continue;
          if (uri.scheme == 'file' && !await File(uri.toFilePath()).exists()) {
            continue;
          }
          if (_workspaceMode == WorkspaceMode.tabs) {
            // The others are opened when they are chosen.
            _sessions.add(
              DocumentSession(id: tab.documentId, name: tab.name)
                ..asleep = true,
            );
          } else {
            await openFromLibrary(tab.documentId, silentNotice: true);
          }
          if (tab.isActive) {
            targetActiveIdx = _sessions.length - 1;
          }
        }
        if (_activeSessionIndex < 0 && _sessions.isNotEmpty) {
          targetActiveIdx ??= _sessions.length - 1;
        }
        if (targetActiveIdx != null &&
            targetActiveIdx >= 0 &&
            targetActiveIdx < _sessions.length &&
            targetActiveIdx != _activeSessionIndex) {
          await _switchToTab(targetActiveIdx);
        }
        if (hasDocument) return;
        _sessions.clear();
      }
    } catch (_) {
      // Fallback to single last-opened document below.
    }
    await _restoreLastOpenedDocument();
  }

  Future<void> _restoreLastOpenedDocument() async {
    if (hasDocument || !mounted) return;
    try {
      final lastId = await database.setting('active_document');
      if (!mounted || lastId == null || lastId.isEmpty) return;
      final uri = Uri.tryParse(lastId);
      if (uri == null) return;
      if (uri.scheme == 'file' && !await File(uri.toFilePath()).exists()) {
        return;
      }
      await openFromLibrary(lastId, silentNotice: true);
    } catch (_) {
      // Falling back to the library screen is safe if the last file moved.
    }
  }

  Future<void> _initDesktopWindow() async {
    if (!Platform.isWindows) return;
    try {
      await windowManager.ensureInitialized();
      await windowManager.setPreventClose(true);
      windowManager.addListener(this);
      await windowManager.setMinimumSize(const Size(720, 520));
    } catch (_) {
      // Window integration is optional; in-app exits still use the same guard.
    }
  }

  Future<void> _finishWindowClose() async {
    await _settleSaves();
    final proceed = await _resolveUnsavedChanges();
    if (!proceed || !mounted) {
      _closing = false;
      return;
    }
    _saveTimer?.cancel();
    await _persistState();
    await _markupSaveQueue;
    await _persistMarkup();
    await _persistLayout();
    await _writeWork();
    await _keepPicture();
    try {
      await windowManager.destroy();
    } catch (_) {
      _closing = false;
    }
  }

  Future<void> refreshLibrary() async {
    try {
      final rows = await database.recentDocuments();
      if (!mounted) return;
      _update(() {
        libraryRows = rows;
        libraryLoading = false;
      });
      await _findMissing(rows);
    } catch (_) {
      if (mounted) _update(() => libraryLoading = false);
    }
  }

  /// Looks which files are still there, after the list is on screen.
  Future<void> _findMissing(List<Map<String, Object?>> rows) async {
    final changed = <Object?, int>{};
    for (var i = 0; i < rows.length; i += 24) {
      await Future.wait([
        for (final row in rows.skip(i).take(24))
          () async {
            final id = row['id'] as String? ?? '';
            final uri = Uri.tryParse(id);
            if (uri == null || uri.scheme != 'file') return;
            final missing = !await File(uri.toFilePath()).exists();
            if (missing == (row['missing'] == 1)) return;
            changed[id] = missing ? 1 : 0;
            await database.setMissing(id, missing);
          }(),
      ]);
      if (!mounted) return;
    }
    if (changed.isEmpty) return;
    _update(
      () => libraryRows = [
        for (final row in libraryRows)
          switch (changed[row['id']]) {
            final missing? => {...row, 'missing': missing},
            null => row,
          },
      ],
    );
  }

  Future<void> open() async {
    if (busy) return;
    try {
      if (Platform.isAndroid) {
        final picked = await const AndroidDocuments().openDocument();
        if (picked == null) return;
        final staged = await _staged(picked.uri);
        await _applyDocument(
          uri: picked.uri,
          path: staged.path,
          knownDigest: staged.digest,
          fileSizeBytes: staged.length,
          readOnly: !staged.writable,
          name: picked.name,
        );
        return;
      }
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: readableExtensions,
      );
      if (files.isEmpty) return;
      final file = files.first;
      final path = file.path;
      if (path == null) {
        throw StateError('The selected document has no local path.');
      }
      if (Platform.isWindows &&
          _workspaceMode == WorkspaceMode.windows &&
          hasDocument) {
        final targetId = Uri.file(path).toString();
        if (documentId != targetId) {
          await _spawnNativeWindowForPath(path);
          return;
        }
      }
      await _applyDocument(path: path, name: file.name);
    } catch (error) {
      notice(
        'Unable to open this file: $error',
        kind: ReadoraNotificationKind.error,
      );
    }
  }

  Future<void> _openFromExplorer(
    String pathOrUri, {
    String? displayName,
    bool isContentUri = false,
  }) async {
    if (busy) return;
    _update(() => _explorerVisible = false);
    if (Platform.isWindows &&
        !isContentUri &&
        _workspaceMode == WorkspaceMode.windows &&
        hasDocument) {
      final targetId = Uri.file(pathOrUri).toString();
      if (documentId != targetId) {
        await _spawnNativeWindowForPath(pathOrUri);
        return;
      }
    }
    if (isContentUri) {
      final uri = Uri.tryParse(pathOrUri);
      if (uri == null) return;
      _update(() => busy = true);
      try {
        await const AndroidDocuments().persistRead(uri);
        final staged = await _staged(uri);
        await _applyDocument(
          uri: uri,
          path: staged.path,
          knownDigest: staged.digest,
          fileSizeBytes: staged.length,
          readOnly: !staged.writable,
          name: displayName ?? 'Document.pdf',
        );
      } catch (error) {
        notice(
          'Unable to open PDF: $error',
          kind: ReadoraNotificationKind.error,
        );
      } finally {
        if (mounted) _update(() => busy = false);
      }
    } else {
      await _applyDocument(
        path: pathOrUri,
        name: displayName ?? pathOrUri.split(RegExp(r'[/\\]')).last,
      );
    }
  }

  void _snapshotCurrentIntoSession() {
    final active = _activeSession;
    if (active == null) return;
    active
      ..id = documentId ?? active.id
      ..name = name
      ..localPath = localPath
      ..sourceUri = sourceUri
      ..sourceDigest = sourceDigest
      ..bytes = bytes
      ..page = page
      ..count = count
      ..zoomPercent = _zoomPercent
      ..viewMode = viewMode
      ..singlePage = singlePage
      ..view = _view
      ..rotationQuarterTurns = rotationQuarterTurns
      ..readOnly = _activeReadOnly
      ..openDurationMs = _lastOpenDurationMs
      ..pendingRestore = currentDestination()
      ..outline = List<PdfOutlineNode>.of(outline)
      ..bookmarkTree = _bookmarkTree
      ..savedTree = _savedTree
      ..marks = _marks
      ..removedMarks = _removedMarks
      ..savedBookmarkTreeState = _savedBookmarkTreeState
      ..bookmarkOverrides = Map<String, int>.of(_bookmarkOverrides)
      ..selectedBookmarkIds = Set<String>.of(_selectedBookmarkIds)
      ..cutBookmarkIds = List<String>.of(_cutBookmarkIds)
      ..saves = _saves
      ..lastActiveAt = DateTime.now();

    active.pendingOutlineSteps
      ..clear()
      ..addAll(_pendingOutlineSteps);
    active.pendingDestinationEdits
      ..clear()
      ..addAll(_pendingDestinationEdits);
    active.bookmarkUndoStack
      ..clear()
      ..addAll(
        _bookmarkUndoStack.map(
          (e) => BookmarkHistoryEntry(
            tree: e.tree,
            bookmarkOverrides: e.bookmarkOverrides,
          ),
        ),
      );
    active.bookmarkRedoStack
      ..clear()
      ..addAll(
        _bookmarkRedoStack.map(
          (e) => BookmarkHistoryEntry(
            tree: e.tree,
            bookmarkOverrides: e.bookmarkOverrides,
          ),
        ),
      );
    if (!identical(active.history.back, history.back)) {
      final backCopy = List<ReadingDestination>.of(history.back);
      active.history.back
        ..clear()
        ..addAll(backCopy);
    }
    if (!identical(active.history.forward, history.forward)) {
      final forwardCopy = List<ReadingDestination>.of(history.forward);
      active.history.forward
        ..clear()
        ..addAll(forwardCopy);
    }
    active.markupController.loadShapes(markupController.allShapes);
    active.syncSaveState();
  }

  Future<void> _persistOpenTabs() async {
    if (widget.initialLaunch?.newWindow == true) return;
    try {
      await database.saveWorkspaceTabs([
        for (var i = 0; i < _sessions.length; i++)
          (
            documentId: _sessions[i].id,
            name: _sessions[i].name,
            isActive: i == _activeSessionIndex,
          ),
      ]);
    } catch (_) {}
  }

  Future<void> _switchToTab(int nextIndex, {bool force = false}) async {
    if ((!force && busy) ||
        nextIndex < 0 ||
        nextIndex >= _sessions.length ||
        nextIndex == _activeSessionIndex) {
      return;
    }
    final target = _sessions[nextIndex];
    if (target.asleep) {
      await openFromLibrary(target.id, silentNotice: true);
      return;
    }
    await _settleSaves();
    _keepPicture();
    await _writeWork();
    _saveTimer?.cancel();
    _snapshotCurrentIntoSession();
    await _persistState();
    await _markupSaveQueue;
    await _persistMarkup();

    target.lastActiveAt = DateTime.now();
    searcher.resetTextSearch();
    searchInput.clear();
    markupController.loadShapes(target.markupController.allShapes);
    markupController.setActive(false);
    cleanReading.reset();
    _openStopwatch = Stopwatch()..start();

    _update(() {
      _chosenMark = null;
      _activeSessionIndex = nextIndex;
      _workTimer?.cancel();
      _work = null;
      _saves = target.saves;
      if (target.localPath case final path? when _staleFiles.remove(path)) {
        _newFileRevision(path);
      }
      documentId = target.id;
      name = target.name;
      localPath = target.localPath;
      sourceUri = target.sourceUri;
      sourceDigest = target.sourceDigest;
      bytes = target.bytes;
      _activeReadOnly = target.readOnly;
      _lastOpenDurationMs = target.openDurationMs;
      page = target.page;
      count = target.count;
      _zoomPercent = target.zoomPercent;
      viewMode = target.viewMode;
      singlePage = target.singlePage;
      rotationQuarterTurns = target.rotationQuarterTurns;
      history = ReadingHistory(
        back: List<ReadingDestination>.of(target.history.back),
        forward: List<ReadingDestination>.of(target.history.forward),
      );
      outline = List<PdfOutlineNode>.of(target.outline);
      _bookmarkTree = target.bookmarkTree;
      _savedTree = target.savedTree;
      _marks = target.marks;
      _removedMarks = target.removedMarks;
      for (final mark in _marks) {
        mark.shown = mark.stored;
      }
      _autoSaveTimer?.cancel();
      _autoSaveFailed = false;
      _stopReading();
      _form = const [];
      _showView(target.view);
      _storedView = null;
      _autoScrolling = false;
      _savedBookmarkTreeState = target.savedBookmarkTreeState;
      _bookmarkOverrides = Map<String, int>.of(target.bookmarkOverrides);
      _selectedBookmarkIds = Set<String>.of(target.selectedBookmarkIds);
      _cutBookmarkIds = List<String>.of(target.cutBookmarkIds);
      _pendingOutlineSteps
        ..clear()
        ..addAll(target.pendingOutlineSteps);
      _pendingDestinationEdits
        ..clear()
        ..addAll(target.pendingDestinationEdits);
      _bookmarkUndoStack
        ..clear()
        ..addAll(
          target.bookmarkUndoStack.map(
            (e) => BookmarkHistoryEntry(
              tree: e.tree,
              bookmarkOverrides: e.bookmarkOverrides,
            ),
          ),
        );
      _bookmarkRedoStack
        ..clear()
        ..addAll(
          target.bookmarkRedoStack.map(
            (e) => BookmarkHistoryEntry(
              tree: e.tree,
              bookmarkOverrides: e.bookmarkOverrides,
            ),
          ),
        );
      _pendingRestore = target.pendingRestore;
      _openingViewer = true;
      revision++;
    });
    try {
      await database.setSetting('active_document', target.id);
    } catch (_) {}
    await _persistOpenTabs();
    await _syncWindowTitle();
  }

  Future<void> _closeTab(int index) async {
    if (index < 0 || index >= _sessions.length) return;
    if (_sessions[index].asleep) {
      _update(() {
        _sessions.removeAt(index).dispose();
        if (index < _activeSessionIndex) _activeSessionIndex--;
      });
      await _persistOpenTabs();
      return;
    }
    if (busy) return;
    if (index != _activeSessionIndex) {
      await _switchToTab(index);
    }
    await _settleSaves();
    if (!await _resolveUnsavedChanges()) return;
    _saveTimer?.cancel();
    await _persistState();
    await _markupSaveQueue;
    await _persistMarkup();

    _keepPicture();
    await _writeWork();
    final removed = _sessions.removeAt(index);
    removed.dispose();
    _letGoOfDocument(removed.id);

    if (_sessions.isEmpty) {
      _activeSessionIndex = -1;
      await _clearReaderToLibrary();
      await _persistOpenTabs();
      return;
    }

    final nextIdx = index.clamp(0, _sessions.length - 1);
    _activeSessionIndex = -1;
    await _switchToTab(nextIdx);
    // A PDF that can't be opened any more leaves no empty tab in front.
    if (_activeSessionIndex < 0 && mounted) {
      _update(() {
        for (final session in _sessions) {
          session.dispose();
        }
        _sessions.clear();
      });
      await _clearReaderToLibrary();
      await _persistOpenTabs();
    }
  }

  Future<void> _closeOtherTabs(int keepIndex) async {
    if (busy || keepIndex < 0 || keepIndex >= _sessions.length) return;
    final keepId = _sessions[keepIndex].id;
    final others = <int>[
      for (var i = _sessions.length - 1; i >= 0; i--)
        if (_sessions[i].id != keepId) i,
    ];
    for (final _ in others) {
      if (!mounted) return;
      final curIdx = _sessions.indexWhere((s) => s.id != keepId);
      if (curIdx >= 0) {
        final hadPending = curIdx == _activeSessionIndex
            ? hasPendingBookmarkEdits
            : _sessions[curIdx].hasPendingBookmarkEdits;
        await _closeTab(curIdx);
        if (hadPending &&
            _sessions.any((s) => s.id != keepId && curIdx < _sessions.length)) {
          // User cancelled closing an unsaved tab; stop closing remaining tabs.
          break;
        }
      }
    }
  }

  Future<void> _closeAllTabs() async {
    while (_sessions.isNotEmpty && mounted) {
      final beforeCount = _sessions.length;
      await _closeTab(_activeSessionIndex.clamp(0, _sessions.length - 1));
      if (_sessions.length == beforeCount) break; // User cancelled
    }
  }

  void _reorderTabs(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _sessions.length) return;
    newIndex = newIndex.clamp(0, _sessions.length - 1);
    if (oldIndex == newIndex) return;
    final activeId = _activeSession?.id;
    _update(() {
      final moved = _sessions.removeAt(oldIndex);
      _sessions.insert(newIndex, moved);
      if (activeId != null) {
        _activeSessionIndex = _sessions.indexWhere((s) => s.id == activeId);
      }
    });
    unawaited(_persistOpenTabs());
  }

  Future<void> _applyDocument({
    String? path,
    Uri? uri,
    Uint8List? data,
    String? knownDigest,
    int? fileSizeBytes,
    bool readOnly = false,
    bool silentNotice = false,
    required String name,
  }) async {
    if (path != null && await _isBook(path, name)) {
      await _openBook(path, uri, name, fileSizeBytes);
      return;
    }
    _closeBook();
    final openWatch = Stopwatch()..start();
    _covers.pause();
    await _settleSaves();
    _keepPicture();
    if (documentId != null) await _writeWork();
    _saveTimer?.cancel();
    if (_activeSession != null) {
      _snapshotCurrentIntoSession();
    }
    await _persistState();
    await _markupSaveQueue;
    await _persistMarkup();

    final id = uri != null
        ? uri.toString()
        : path != null
        ? Uri.file(path).toString()
        : 'mem://${DateTime.now().microsecondsSinceEpoch}';

    // Tab deduplication: if this exact document is already open in a tab,
    // activate that tab instead of creating a duplicate session.
    final existingIdx = _sessions.indexWhere((s) => s.id == id);
    if (existingIdx >= 0 && !_sessions[existingIdx].asleep) {
      if (existingIdx != _activeSessionIndex) {
        await _switchToTab(existingIdx, force: true);
      }
      if (!silentNotice) {
        notice('Switched to open tab "$name".');
      }
      return;
    }

    int? resolvedSize = fileSizeBytes;
    bool effectiveReadOnly = readOnly;
    if (path != null && resolvedSize == null) {
      try {
        final f = File(path);
        if (await f.exists()) {
          resolvedSize = await f.length();
        }
      } catch (_) {}
    }

    // A quick look at the size, the time and both ends of the file. Hashing all of it took seconds.
    final digest =
        knownDigest ?? (path != null ? await fingerprint(path) : null);

    StoredReaderState? restored;
    BookmarkTreeState? savedTreeState;
    var view = const DocumentView();
    WorkJournal? work;
    final loadedShapes = <MarkupShape>[];
    final loadedOverrides = <String, int>{};
    try {
      if (digest != null && !await database.knows(id)) {
        await _findMoved(id, name, digest);
      }
      await database.ensureDocument(id, name);
      await database.setMissing(id, false);
      restored = await database.loadState(id);
      savedTreeState = await _loadBookmarkTreeState(id);
      view = DocumentView.decode(
        await database.setting(DocumentView.settingKey(id)),
      );
      work = WorkJournal.decode(
        await database.setting(WorkJournal.settingKey(id)),
      );
      final rawAnnotations = await database.loadAnnotations(id);
      for (final raw in rawAnnotations) {
        final parsed = MarkupShape.decode(raw);
        if (parsed != null) loadedShapes.add(parsed);
      }
      final overrides = await database.loadBookmarkOverrides(id);
      for (final entry in overrides.entries) {
        loadedOverrides[entry.key] = entry.value.page;
      }
      await database.setSetting('active_document', id);
    } catch (_) {
      notice(
        'Reading history could not be loaded.',
        kind: ReadoraNotificationKind.warning,
      );
    }
    if (!mounted) return;
    searcher.resetTextSearch();
    searchInput.clear();
    markupController.loadShapes(loadedShapes);
    markupController.setActive(false);
    cleanReading.reset();
    toolbarVisibility.onDocumentOpened();
    if (panelVisible) {
      bookmarkAutoHide.onPanelOpened();
    } else {
      bookmarkAutoHide.onPanelClosed();
    }

    final session = DocumentSession(
      id: id,
      name: name,
      localPath: path,
      sourceUri: uri,
      sourceDigest: digest,
      bytes: data,
      fileSizeBytes: resolvedSize,
      readOnly: effectiveReadOnly,
      viewMode: ReaderViewMode.fromName(restored?.fitMode),
      singlePage: restored?.singlePage ?? false,
      rotationQuarterTurns: restored?.rotation ?? 0,
      savedBookmarkTreeState: savedTreeState,
      history: ReadingHistory(
        back: List<ReadingDestination>.of(
          restored?.history.back ?? const <ReadingDestination>[],
        ),
        forward: List<ReadingDestination>.of(
          restored?.history.forward ?? const <ReadingDestination>[],
        ),
      ),
      bookmarkOverrides: loadedOverrides,
      pendingRestore: restored?.destination,
    );
    session.markupController.loadShapes(loadedShapes);
    session.view = view;
    _openStopwatch = openWatch;
    if (path != null) _newFileRevision(path);

    _update(() {
      if (existingIdx >= 0) {
        _sessions[existingIdx].dispose();
        _sessions[existingIdx] = session;
        _activeSessionIndex = existingIdx;
      } else {
        _sessions.add(session);
        _activeSessionIndex = _sessions.length - 1;
      }
      bytes = data;
      _pendingDestinationEdits.clear();
      _clearPendingOutlineReorg();
      _work = work;
      _saves = work?.saves ?? 0;
      _bookmarkOverrides = loadedOverrides;
      sourceDigest = digest;
      sourceUri = uri;
      localPath = path;
      documentId = id;
      _activeReadOnly = effectiveReadOnly;
      history = ReadingHistory(
        back: List<ReadingDestination>.of(
          restored?.history.back ?? const <ReadingDestination>[],
        ),
        forward: List<ReadingDestination>.of(
          restored?.history.forward ?? const <ReadingDestination>[],
        ),
      );
      this.name = name;
      revision++;
      page = 1;
      count = 0;
      _zoomPercent = 100;
      outline = [];
      _savedBookmarkTreeState = savedTreeState;
      viewMode = ReaderViewMode.fromName(restored?.fitMode);
      singlePage = restored?.singlePage ?? false;
      rotationQuarterTurns = restored?.rotation ?? 0;
      _showView(view);
      _storedView = (id, view.encode());
      _pendingRestore = restored?.destination;
      _openingViewer = true;
    });
    await _persistOpenTabs();
    await _syncWindowTitle();
    await refreshLibrary();
    if (!silentNotice) {
      notice('Opened "$name".', kind: ReadoraNotificationKind.info);
    }
  }

  /// A PDF is known by its size and its content, without the time and the place.
  String _contentOf(String digest) {
    final parts = digest.split('-');
    return parts.length == 3 ? '${parts[0]}-${parts[2]}' : digest;
  }

  /// Gives a PDF that was moved or renamed its old entry with the place, the drawings and the rest.
  Future<void> _findMoved(String id, String name, String digest) async {
    for (final old in await database.withContent(_contentOf(digest))) {
      final uri = Uri.tryParse(old);
      if (uri == null || uri.scheme != 'file') continue;
      if (await File(uri.toFilePath()).exists()) continue;
      await database.relinkDocument(old, id, name);
      notice('This PDF was moved. Your reading place came along.');
      return;
    }
  }

  Future<void> _rememberContent() async {
    final id = documentId;
    final path = localPath;
    final digest = sourceDigest;
    if (id == null || path == null || digest == null || count == 0) return;
    try {
      await database.rememberContent(
        id,
        pages: count,
        size: await File(path).length(),
        content: _contentOf(digest),
      );
    } catch (_) {
      // The library then shows a little less.
    }
  }

  Future<void> openFromLibrary(String id, {bool silentNotice = false}) async {
    if (busy) return;
    final uri = Uri.tryParse(id);
    if (uri == null) {
      notice(
        'This library entry is not a readable location.',
        kind: ReadoraNotificationKind.warning,
      );
      return;
    }
    if (Platform.isWindows &&
        uri.scheme == 'file' &&
        _workspaceMode == WorkspaceMode.windows &&
        hasDocument &&
        documentId != id) {
      final path = uri.toFilePath();
      if (await File(path).exists()) {
        await _spawnNativeWindowForPath(path);
        return;
      }
    }
    _update(() => busy = true);
    try {
      if (uri.scheme == 'file') {
        final path = uri.toFilePath();
        if (!await File(path).exists()) {
          notice(
            'This PDF has moved. Use Relink to locate it.',
            kind: ReadoraNotificationKind.warning,
          );
          return;
        }
        await _applyDocument(
          path: path,
          name: path.split(RegExp(r'[/\\]')).last,
          silentNotice: silentNotice,
        );
      } else if (uri.scheme == 'content') {
        await const AndroidDocuments().persistRead(uri);
        final staged = await _staged(uri);
        await _applyDocument(
          uri: uri,
          path: staged.path,
          knownDigest: staged.digest,
          fileSizeBytes: staged.length,
          readOnly: !staged.writable,
          name: _libraryName(id),
          silentNotice: silentNotice,
        );
      } else {
        notice(
          'This library entry cannot be opened on this platform.',
          kind: ReadoraNotificationKind.warning,
        );
      }
    } catch (error) {
      if ((error is PlatformException || error is FileSystemException) &&
          uri.scheme == 'content') {
        try {
          await database.setMissing(id, true);
          await refreshLibrary();
        } catch (_) {}
      }
      notice(
        'Unable to open this PDF: $error',
        kind: ReadoraNotificationKind.error,
      );
    } finally {
      if (mounted) _update(() => busy = false);
    }
  }

  String _libraryName(String id) {
    for (final row in libraryRows) {
      if (row['id'] == id) return (row['name'] as String?) ?? 'Document';
    }
    return 'Document';
  }

  Future<void> togglePin(String id) async {
    final row = libraryRows.where((r) => r['id'] == id).firstOrNull;
    await _pinAll([id], row?['pinned'] != 1);
  }

  Future<void> _pinAll(List<String> ids, bool pinned) async {
    try {
      for (final id in ids) {
        await database.setPinned(id, pinned);
      }
      if (!mounted) return;
      _update(
        () => libraryRows = [
          for (final row in libraryRows)
            ids.contains(row['id']) ? {...row, 'pinned': pinned ? 1 : 0} : row,
        ],
      );
    } catch (error) {
      notice('The pin could not be updated: $error');
    }
  }

  Future<void> removeFromLibrary(String id) => _removeAll([id]);

  /// Takes PDFs out of the library. The files stay, and Undo brings all back.
  Future<void> _removeAll(List<String> ids) async {
    final kept = <Map<String, List<Map<String, Object?>>>>[];
    try {
      for (final id in ids) {
        kept.add(await database.takeOut(id));
        if (documentId == id) _update(() => documentId = null);
      }
    } catch (error) {
      notice('The library entry could not be removed: $error');
    }
    if (!mounted) return;
    if (kept.isEmpty) return;
    _update(
      () => libraryRows = [
        for (final row in libraryRows)
          if (!ids.take(kept.length).contains(row['id'])) row,
      ],
    );
    notice(
      kept.length == 1
          ? 'Removed from the library. The PDF was not deleted.'
          : '${kept.length} removed from the library. No PDF was deleted.',
      actionLabel: 'Undo',
      onAction: () async {
        try {
          for (final entry in kept) {
            await database.putBack(entry);
          }
          await refreshLibrary();
        } catch (_) {
          notice('The entries could not be brought back.');
        }
      },
    );
    for (final id in ids) {
      unawaited(_covers.remove(id).catchError((_) {}));
    }
  }

  Future<void> relinkFromLibrary(String id) async {
    try {
      String? newId;
      String? newName;
      if (Platform.isAndroid) {
        final picked = await const AndroidDocuments().openDocument();
        if (picked == null) return;
        newId = picked.uri.toString();
        newName = picked.name;
      } else {
        final files = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: readableExtensions,
        );
        if (files.isEmpty) return;
        final path = files.first.path;
        if (path == null) {
          notice('The selected document has no local path.');
          return;
        }
        newId = Uri.file(path).toString();
        newName = files.first.name;
      }
      await database.relinkDocument(id, newId, newName);
      await refreshLibrary();
      notice('Library entry relinked: $newName');
    } catch (error) {
      notice('The document could not be relinked: $error');
    }
  }

  /// Returns true only when it is safe to leave the current document.
  Future<bool> _resolveUnsavedChanges() async {
    if (!hasPendingBookmarkEdits) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('Unsaved changes'),
        content: Text(
          'Your changes for "$name" are not saved in the PDF yet. Save them, discard them, or cancel.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: const Text("Don't save"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (choice == 'discard') {
      await _dropWork();
      return true;
    }
    if (choice == 'save') return _savePendingChanges();
    return false;
  }

  Future<bool> _savePendingChanges() async {
    if (Platform.isWindows) return saveInPlace();
    if (Platform.isAndroid) {
      if (!_activeReadOnly) return saveInPlace();
      return saveAndroidAs();
    }
    return false;
  }

  Future<void> closeDocument() async {
    if (busy || !hasDocument) return;
    if (_activeSessionIndex >= 0 && _activeSessionIndex < _sessions.length) {
      await _closeTab(_activeSessionIndex);
      return;
    }
    await _settleSaves();
    if (!await _resolveUnsavedChanges()) return;
    _saveTimer?.cancel();
    await _persistState();
    await _markupSaveQueue;
    await _persistMarkup();
    await _clearReaderToLibrary();
  }

  Future<void> _clearReaderToLibrary() async {
    try {
      await database.setSetting('active_document', '');
    } catch (_) {}
    if (immersive) {
      await ImmersiveMode.exit();
    }
    if (!mounted) return;
    searcher.resetTextSearch();
    searchInput.clear();
    markupController.clearDocument();
    cleanReading.reset();
    toolbarVisibility.onDocumentClosed();
    bookmarkAutoHide.onPanelClosed();
    _setViewLock(false);
    _update(() {
      localPath = null;
      bytes = null;
      sourceUri = null;
      _pendingDestinationEdits.clear();
      _clearPendingOutlineReorg();
      _bookmarkOverrides = <String, int>{};
      sourceDigest = null;
      documentId = null;
      _activeReadOnly = false;
      _explorerVisible = false;
      name = '';
      page = 1;
      count = 0;
      _zoomPercent = 100;
      outline = [];
      _savedBookmarkTreeState = null;
      _showView(const DocumentView());
      history = ReadingHistory();
      rotationQuarterTurns = 0;
      immersive = false;
      searchVisible = false;
      _pendingRestore = null;
      revision++;
    });
    await _syncWindowTitle();
    await refreshLibrary();
  }

  // ---------------------------------------------------------------------------
  // Reader composition
  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // Passwords
  // ---------------------------------------------------------------------------

  PdfPasswordProvider _passwordProvider() {
    final id = documentId ?? name;
    var tries = 0;
    return () async {
      final known = _passwords[id];
      if (tries++ == 0 && known != null) return known;
      if (!mounted) return null;
      final typed = await _askPassword(wrong: tries > 1);
      if (typed == null) {
        _passwords.remove(id);
      } else {
        _passwords[id] = typed;
      }
      return typed;
    };
  }

  Future<String?> _askPassword({required bool wrong}) async {
    final field = TextEditingController();
    final typed = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: const Text('This PDF has a password'),
        content: TextField(
          controller: field,
          autofocus: true,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: InputDecoration(
            labelText: tr('Password'),
            errorText: tr(wrong ? 'That password is not right.' : null),
          ),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('Open'),
          ),
        ],
      ),
    );
    _disposeLater(field);
    return typed;
  }

  Widget _viewerError(
    BuildContext context,
    Object error,
    StackTrace? stackTrace,
    PdfDocumentRef documentRef,
  ) {
    final locked = error is PdfPasswordException;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(locked ? Icons.lock_outline : Icons.error_outline, size: 40),
            const SizedBox(height: 12),
            Text(
              locked
                  ? 'This PDF opens with its password.'
                  : _whyNotOpened(error),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                TextButton(
                  onPressed: () => unawaited(closeDocument()),
                  child: const Text('Close'),
                ),
                if (!locked && localPath != null)
                  TextButton(
                    onPressed: () => unawaited(_repair()),
                    child: const Text('Repair a copy…'),
                  ),
                FilledButton(
                  onPressed: () => _update(() {
                    _newFileRevision(localPath ?? '');
                    revision++;
                  }),
                  child: Text(locked ? 'Enter password' : 'Try again'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
