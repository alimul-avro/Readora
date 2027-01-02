part of '../../main.dart';

/// Showing and changing bookmarks.
extension _ScreenBookmarks on _ReaderScreenState {
  String _outlineExpandedKey(String docId) => 'outline_tree:$docId';

  Future<BookmarkTreeState?> _loadBookmarkTreeState(String docId) async {
    try {
      final raw = await database.panelPreference(_outlineExpandedKey(docId));
      if (raw == null || raw.isEmpty) return null;
      return BookmarkTreeState.decode(raw);
    } catch (_) {
      // Ignore corrupt preference and fall back to default expansion.
    }
    return null;
  }

  Future<void> _saveBookmarkTreeState(BookmarkTreeState state) async {
    final id = documentId;
    if (id == null) return;
    _savedBookmarkTreeState = state;
    try {
      await database.setPanelPreference(
        _outlineExpandedKey(id),
        state.encode(),
      );
    } catch (_) {
      // Best-effort persistence.
    }
  }

  Future<void> openOutline(
    PdfOutlineNode node,
    List<int> path,
    String stableId,
  ) async {
    if (!controller.isReady) return;
    final pageCount = controller.pageCount;
    final overridePage = _bookmarkOverrides[stableId];
    final effectivePage = BookmarkDestinationMath.resolveEffectivePage(
      overridePage: overridePage,
      pdfDestPage: node.dest?.pageNumber,
      pageCount: pageCount,
    );
    if (effectivePage == null) return;
    final currentPage = controller.pageNumber ?? page;
    if (effectivePage != currentPage) {
      history.record(currentDestination());
      _snapshotCurrentIntoSession();
    }
    _update(() {});
    // When a persisted destination override exists, navigate deterministically
    // to that exact one-based page so it can never fall back to page 1.
    if (overridePage != null || node.dest == null) {
      final top = topFor(_topsHere, stableId, effectivePage);
      if (top == null ||
          !await controller.goToDest(destAt(effectivePage, top))) {
        await controller.goToPage(pageNumber: effectivePage);
      }
      await _applyCrop(effectivePage);
      if (mounted) {
        _update(() {
          page = controller.pageNumber ?? effectivePage;
          _activeSession?.page = page;
        });
      }
      _snapshotCurrentIntoSession();
      unawaited(_persistState());
      return;
    }
    final ok = await controller.goToDest(node.dest);
    if (!ok) {
      await controller.goToPage(pageNumber: effectivePage);
    }
    await _applyCrop(effectivePage);
    if (mounted) {
      _update(() {
        page = controller.pageNumber ?? effectivePage;
        _activeSession?.page = page;
      });
    }
    _snapshotCurrentIntoSession();
    unawaited(_persistState());
  }

  /// Instant, zero-freeze destination assignment for both Windows and Android.
  ///
  /// Reads the live visible page directly from [controller], validates bounds,
  /// updates in-memory bookmark overrides without reloading the PDF viewer or
  /// reading the PDF file into memory, and commits atomically to SQLite.
  Future<void> setBookmarkToCurrentPage(
    List<int> path,
    String? title,
    String stableId,
  ) async {
    if (!hasDocument || !controller.isReady) return;
    final totalPages = controller.pageCount > 0 ? controller.pageCount : count;
    final livePage = controller.pageNumber ?? page;
    final int validPage;
    try {
      validPage = BookmarkDestinationMath.validateOneBasedPage(
        livePage,
        totalPages,
      );
    } catch (_) {
      notice(
        'That page is outside this document. The bookmark was not changed.',
      );
      return;
    }
    final label = (title?.trim().isNotEmpty == true)
        ? title!.trim()
        : 'Bookmark';
    final top = _topOnPage(validPage);
    _update(() {
      if (top == null) {
        _topsHere.remove(stableId);
      } else {
        _topsHere[stableId] = (page: validPage, top: top);
      }
      _bookmarkOverrides = {..._bookmarkOverrides, stableId: validPage};
      _pendingDestinationEdits[stableId] = (
        path: List<int>.unmodifiable(path),
        page: validPage,
        title: label,
      );
    });
    _scheduleAutoSave();
    final id = documentId;
    if (id != null && !stableId.startsWith(_ReaderScreenState._newBookmark)) {
      try {
        await database.upsertBookmarkOverride(
          documentId: id,
          bookmarkId: stableId,
          page: validPage,
          path: path.join('.'),
          title: label,
        );
      } catch (_) {
        notice(
          'Bookmark "$label" points to page $validPage for this session, '
          'but local persistence failed.',
        );
        return;
      }
    }
    notice('Bookmark "$label" now points to page $validPage.');
  }

  /// All bookmark changes that the PDF doesn't have yet, also pages that were set in an earlier
  /// session and never saved.
  PdfChange _pendingBookmarkChange() {
    final paths = BookmarkMoveEngine.indexPaths(_bookmarkTree);
    return OutlineChange(List<OutlineStep>.of(_pendingOutlineSteps), [
      for (final MapEntry(key: id, value: target) in _bookmarkOverrides.entries)
        if (paths[id] != null && target >= 1 && target <= count)
          (
            path: paths[id]!,
            pageIndex: target - 1,
            top: topFor(_topsHere, id, target),
          ),
    ], _savedShape);
  }

  BookmarkTops get _topsHere => _bookmarkTops[documentId ?? name] ??= {};

  /// Shows [tree] with the pages [pages], and finds what the PDF needs for that.
  void _showBookmarks(List<BookmarkNode> tree, Map<String, int> pages) {
    final diff = diffOutline(_savedTree ?? const [], tree, pages, _topsHere);
    final paths = BookmarkMoveEngine.indexPaths(diff.tree);
    _bookmarkTree = diff.tree;
    outline = _toPdfOutlineNodes(diff.tree);
    _pendingOutlineSteps
      ..clear()
      ..addAll(diff.steps);
    _bookmarkOverrides = Map<String, int>.of(diff.pages);
    _pendingDestinationEdits
      ..clear()
      ..addAll({
        for (final MapEntry(key: id, value: page) in diff.pages.entries)
          id: (path: paths[id]!, page: page, title: ''),
      });
  }

  /// The PDF has the bookmarks [tree] now. Nothing has to be loaded again. Changes that were made
  /// during the save are still to be saved.
  void _bookmarksSaved(
    List<BookmarkNode> tree,
    Map<String, int> pages,
    BookmarkTops tops,
  ) {
    _savedTree = withPages(tree, pages, tops);
    _savedShape = outlineShape(_toPdfOutlineNodes(_savedTree!));
    _showBookmarks(_bookmarkTree, _bookmarkOverrides);
  }

  List<BookmarkMoveNode<PdfOutlineNode>> _buildBookmarkTree(
    List<PdfOutlineNode> nodes,
  ) {
    List<OutlineNodeIdentity> toIdentity(List<PdfOutlineNode> items) => [
      for (final item in items)
        OutlineNodeIdentity(
          title: item.title,
          pageNumber: item.dest?.pageNumber,
          children: toIdentity(item.children),
        ),
    ];
    final ids = BookmarkTreeState.buildStableIds(toIdentity(nodes));
    List<BookmarkMoveNode<PdfOutlineNode>> buildNodes(
      List<PdfOutlineNode> items,
      List<int> prefix,
    ) => [
      for (var i = 0; i < items.length; i++)
        BookmarkMoveNode<PdfOutlineNode>(
          id: ids[[...prefix, i].join('.')] ?? [...prefix, i].join('.'),
          title: items[i].title,
          payload: items[i],
          children: buildNodes(items[i].children, [...prefix, i]),
        ),
    ];
    return buildNodes(nodes, const []);
  }

  List<PdfOutlineNode> _toPdfOutlineNodes(
    List<BookmarkMoveNode<PdfOutlineNode>> nodes,
  ) => [
    for (final node in nodes)
      PdfOutlineNode(
        title: node.payload.title,
        dest: node.payload.dest,
        children: _toPdfOutlineNodes(node.children),
      ),
  ];

  BookmarkHistoryEntry _bookmarksNow() => BookmarkHistoryEntry(
    tree: _bookmarkTree,
    bookmarkOverrides: Map<String, int>.of(_bookmarkOverrides),
  );

  void _recordBookmarkUndo() {
    _bookmarkUndoStack.add(_bookmarksNow());
    if (_bookmarkUndoStack.length > 50) {
      _bookmarkUndoStack.removeAt(0);
    }
    _bookmarkRedoStack.clear();
  }

  void _commitBookmarkMoveResult(
    BookmarkMoveResult<PdfOutlineNode> result, {
    String? noticeMessage,
  }) {
    if (!result.changed) return;
    _recordBookmarkUndo();

    // Update pending destination edit paths to match post-move locations while
    // preserving every bookmark's stable ID and target page.
    for (final entry in _pendingDestinationEdits.entries.toList()) {
      final updatedPath = result.pathsById[entry.key];
      if (updatedPath != null) {
        _pendingDestinationEdits[entry.key] = (
          path: updatedPath,
          page: entry.value.page,
          title: entry.value.title,
        );
      }
    }

    BookmarkTreeState? expandedTreeState;
    if (result.autoExpandParentId != null) {
      final nextState = BookmarkTreeState(
        expanded: _savedBookmarkTreeState?.expanded,
        collapsed: _savedBookmarkTreeState?.collapsed,
      )..setExpanded(result.autoExpandParentId!, true);
      expandedTreeState = nextState;
    }

    _update(() {
      _bookmarkTree = result.roots;
      outline = _toPdfOutlineNodes(result.roots);
      _pendingOutlineSteps.addAll(result.steps);
      if (expandedTreeState != null) {
        _savedBookmarkTreeState = expandedTreeState;
      }
    });
    if (expandedTreeState != null) {
      unawaited(_saveBookmarkTreeState(expandedTreeState));
    }
    if (noticeMessage != null) {
      notice(noticeMessage);
    }
    _scheduleAutoSave();
    unawaited(_syncWindowTitle());
  }

  Future<void> _moveBookmarks(
    List<String> sourceIds,
    String targetId,
    BookmarkDropPosition position,
  ) async {
    if (busy || !hasDocument || _bookmarkTree.isEmpty) return;
    if (!(Platform.isWindows && localPath != null) &&
        !(Platform.isAndroid && sourceUri != null)) {
      notice(
        'Bookmark reorganization is unavailable until safe saving is supported for this document provider.',
      );
      return;
    }
    final validation = BookmarkMoveEngine.validateMultiMove(
      _bookmarkTree,
      sourceIds,
      targetId,
      position,
    );
    if (!validation.isValid) {
      notice(validation.reason ?? 'That bookmark move is not valid.');
      return;
    }
    if (validation.isNoOp) return;
    try {
      final result = BookmarkMoveEngine.moveMultiple(
        _bookmarkTree,
        sourceIds,
        targetId,
        position,
      );
      _commitBookmarkMoveResult(result);
    } on StateError catch (error) {
      notice('Bookmark was not moved: ${error.message}');
    } catch (_) {
      notice('Bookmark was not moved. The outline is unchanged.');
    }
  }

  Future<void> _applyStructuralBookmarkAction(
    String action,
    String sourceId,
  ) async {
    if (busy || !hasDocument || _bookmarkTree.isEmpty) return;
    if (action == 'color') return _colorBookmarks(sourceId);
    if (action == 'sortInside' || action == 'sortLevel') {
      return _sortBookmarks(sourceId, inside: action == 'sortInside');
    }
    try {
      final result = switch (action) {
        'up' => BookmarkMoveEngine.moveUp(_bookmarkTree, sourceId),
        'down' => BookmarkMoveEngine.moveDown(_bookmarkTree, sourceId),
        'indent' => BookmarkMoveEngine.indent(_bookmarkTree, sourceId),
        'outdent' => BookmarkMoveEngine.outdent(_bookmarkTree, sourceId),
        'moveToRoot' => BookmarkMoveEngine.moveToTopLevel(
          _bookmarkTree,
          sourceId,
        ),
        _ => throw StateError('Unknown bookmark reorganization action.'),
      };
      _commitBookmarkMoveResult(result);
    } on StateError catch (error) {
      notice(error.message);
    } catch (_) {
      notice('Bookmark could not be moved.');
    }
  }

  /// Shows [tree] as one step that can be undone.
  Future<bool> _replaceBookmarks(List<BookmarkNode> Function() tree) async {
    try {
      await _ensureEditable();
    } catch (error) {
      notice('${_problem(error)} Nothing was changed.');
      return false;
    }
    if (!mounted) return false;
    _recordBookmarkUndo();
    _update(() => _showBookmarks(tree(), _bookmarkOverrides));
    _scheduleAutoSave();
    unawaited(_syncWindowTitle());
    return true;
  }

  Future<void> _sortBookmarks(String id, {required bool inside}) async {
    List<BookmarkNode> sort(List<BookmarkNode> nodes) {
      final here = nodes.any((node) => node.id == id);
      if (here && !inside) return sortedByPage(nodes, _pageOfBookmark);
      return [
        for (final node in nodes)
          node.id == id
              ? node.copyWith(
                  children: sortedByPage(node.children, _pageOfBookmark),
                )
              : node.copyWith(children: here ? null : sort(node.children)),
      ];
    }

    if (await _replaceBookmarks(() => sort(_bookmarkTree))) {
      notice(
        'Sorted by page.',
        actionLabel: 'Undo',
        onAction: _undoBookmarkMove,
      );
    }
  }

  Future<void> _checkBookmarks() async {
    if (!hasDocument || _savedTree == null) return;
    final faults = findBookmarkFaults(_bookmarkTree, count, _pageOfBookmark);
    if (faults.isEmpty) {
      notice('All bookmarks are fine.');
      return;
    }
    final ids = await showBookmarkCheck(context, faults);
    if (ids == null || !mounted) return;
    if (await _replaceBookmarks(() => withoutBookmarks(_bookmarkTree, ids))) {
      notice(
        ids.length == 1
            ? 'Bookmark deleted.'
            : '${ids.length} bookmarks deleted.',
        actionLabel: 'Undo',
        onAction: _undoBookmarkMove,
      );
    }
  }

  /// How far up on [page] the window starts, in points, or null when it shows the page from its
  /// top or doesn't show it at the top of the window.
  double? _topOnPage(int page) {
    final pdfPage = controller.document.pages[page - 1];
    if (pdfPage.rotation != PdfPageRotation.none) return null;
    final rect = controller.layout.pageLayouts[page - 1];
    final down = (controller.visibleRect.top - rect.top) / rect.height;
    if (!down.isFinite || down < .04 || down >= 1) return null;
    return (pdfPage.height * (1 - down)).roundToDouble();
  }

  void _undoBookmarkMove() =>
      _stepBookmarkHistory(_bookmarkUndoStack, _bookmarkRedoStack);

  void _redoBookmarkMove() =>
      _stepBookmarkHistory(_bookmarkRedoStack, _bookmarkUndoStack);

  void _stepBookmarkHistory(
    List<BookmarkHistoryEntry> from,
    List<BookmarkHistoryEntry> to,
  ) {
    if (from.isEmpty) return;
    final entry = from.removeLast();
    to.add(_bookmarksNow());
    _update(() => _showBookmarks(entry.tree, entry.bookmarkOverrides));
    _scheduleAutoSave();
    unawaited(_syncWindowTitle());
  }

  void _cutSelectedBookmarks() {
    if (_selectedBookmarkIds.isEmpty || _bookmarkTree.isEmpty) return;
    final normalized = BookmarkMoveEngine.normalizeSelection(
      _bookmarkTree,
      _selectedBookmarkIds,
    );
    if (normalized.isEmpty) return;
    _update(() => _cutBookmarkIds = normalized);
    notice(
      normalized.length == 1
          ? 'Bookmark cut. Select a target and press Ctrl+V to paste.'
          : '${normalized.length} bookmarks cut. Select a target and press Ctrl+V to paste.',
    );
  }

  Future<void> _pasteCutBookmarks() async {
    if (_cutBookmarkIds.isEmpty || _bookmarkTree.isEmpty) return;
    final targetId = _selectedBookmarkIds.isNotEmpty
        ? _selectedBookmarkIds.first
        : _bookmarkTree.last.id;
    final toPaste = List<String>.of(_cutBookmarkIds);
    await _moveBookmarks(toPaste, targetId, BookmarkDropPosition.after);
    if (mounted) {
      _update(() => _cutBookmarkIds = const <String>[]);
    }
  }

  List<Object?> outlineShape(List<PdfOutlineNode> nodes) =>
      nodes.map((n) => <Object?>[n.title, outlineShape(n.children)]).toList();

  Future<String?> askText(String title, {String initial = ''}) async {
    final field = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: Text(title),
        content: TextField(
          controller: field,
          autofocus: true,
          decoration: InputDecoration(labelText: tr('Title')),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    _disposeLater(field);
    return result?.trim().isEmpty == true ? null : result?.trim();
  }

  /// A dialog still shows its text field while it fades out.
  void _disposeLater(TextEditingController field) =>
      Timer(const Duration(seconds: 1), field.dispose);

  void notice(
    String message, {
    ReadoraNotificationKind kind = ReadoraNotificationKind.info,
    String? title,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!mounted) return;
    _notifications.notify(
      message: message,
      title: title,
      kind: kind,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  Future<void> editOutline(
    String action, {
    List<int>? path,
    String? initial,
    String? stableId,
    bool quick = false,
    int? onPage,
  }) async {
    if (action == 'destination' && path != null && stableId != null) {
      await setBookmarkToCurrentPage(path, initial, stableId);
      return;
    }
    if (busy || !hasDocument || !controller.isReady || _savedTree == null) {
      return;
    }
    if (!(Platform.isWindows && localPath != null) &&
        !(Platform.isAndroid && sourceUri != null)) {
      notice(
        'Bookmark editing is unavailable until safe saving is supported for this document provider.',
      );
      return;
    }
    final livePage = onPage ?? controller.pageNumber ?? page;
    String? title;
    String? added;
    if (quick && (action == 'add' || action == 'rename')) {
      title = initial;
    } else if (action == 'add' || action == 'rename') {
      title = await askText(
        action == 'add' ? 'Add bookmark at page $livePage' : 'Rename bookmark',
        initial: initial ?? '',
      );
      if (title == null || !mounted) return;
    }
    if (action == 'delete' && !(quick && _bookmarkAt(path!).children.isEmpty)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => GlassDialog(
          title: const Text('Delete bookmark?'),
          content: Text(
            'This also deletes the bookmarks inside it.'
            '${_savesByItself ? '' : ' The PDF changes when you save.'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    _update(() => busy = true);
    try {
      await _ensureEditable();
      if (!mounted) return;
      final List<BookmarkMoveNode<PdfOutlineNode>> tree;
      final OutlineStep step;
      switch (action) {
        case 'add':
          final parent = path ?? const <int>[];
          final top = onPage == null ? _topOnPage(livePage) : null;
          step = OutlineAddStep(parent, title!, livePage - 1, top);
          tree = BookmarkMoveEngine.add(
            _bookmarkTree,
            parent,
            BookmarkMoveNode<PdfOutlineNode>(
              id: added =
                  '$_ReaderScreenState._newBookmark${DateTime.now().microsecondsSinceEpoch}',
              title: title,
              payload: PdfOutlineNode(
                title: title,
                dest: destAt(livePage, top),
                children: const [],
              ),
              children: const [],
            ),
          );
        case 'rename':
          step = OutlineRenameStep(List<int>.of(path!), title!);
          tree = BookmarkMoveEngine.update(
            _bookmarkTree,
            path,
            (node) => BookmarkMoveNode<PdfOutlineNode>(
              id: node.id,
              title: title!,
              color: node.color,
              payload: PdfOutlineNode(
                title: title,
                dest: node.payload.dest,
                children: node.payload.children,
              ),
              children: node.children,
            ),
          );
        case 'delete':
          step = OutlineDeleteStep(List<int>.of(path!));
          tree = BookmarkMoveEngine.remove(_bookmarkTree, path);
        default:
          throw StateError('Unknown bookmark action.');
      }
      _recordBookmarkUndo();
      _update(() {
        _bookmarkTree = tree;
        outline = _toPdfOutlineNodes(tree);
        _pendingOutlineSteps.add(step);
      });
      _scheduleAutoSave();
      unawaited(_syncWindowTitle());
      notice(
        switch (action) {
          'add' when quick => 'Bookmarked as "$title".',
          'add' => 'Bookmark added at page $livePage.',
          'rename' => 'Bookmark renamed.',
          _ => 'Bookmark deleted.',
        },
        actionLabel: quick
            ? (added != null ? 'Rename' : 'Undo')
            : _savesByItself
            ? null
            : 'Save to PDF',
        onAction: quick
            ? () {
                if (added == null) {
                  // Only while that deletion is the last change.
                  if (identical(_bookmarkTree, tree)) _undoBookmarkMove();
                  return;
                }
                final path = BookmarkMoveEngine.indexPaths(
                  _bookmarkTree,
                )[added];
                if (path != null) {
                  unawaited(editOutline('rename', path: path, initial: title));
                }
              }
            : _savesByItself
            ? null
            : () => unawaited(_savePendingChanges()),
      );
    } on UnsupportedError catch (error) {
      notice(
        '${error.message ?? 'This PDF cannot be edited.'} Nothing was changed.',
      );
    } on StateError catch (error) {
      notice('Bookmark was not changed: ${error.message}');
    } on RemoteError catch (error) {
      notice('Bookmark was not changed: ${_workerMessage(error)}');
    } catch (_) {
      notice('Bookmark was not changed. The PDF is unchanged.');
    } finally {
      if (mounted) _update(() => busy = false);
    }
  }

  List<int>? _findOutlinePathForPage(
    List<PdfOutlineNode> nodes,
    int targetPage, [
    List<int> prefix = const [],
  ]) {
    for (var i = 0; i < nodes.length; i++) {
      final path = [...prefix, i];
      if (nodes[i].dest?.pageNumber == targetPage) return path;
      final childHit = _findOutlinePathForPage(
        nodes[i].children,
        targetPage,
        path,
      );
      if (childHit != null) return childHit;
    }
    return null;
  }

  BookmarkNode _bookmarkAt(List<int> path) {
    var node = _bookmarkTree[path.first];
    for (final index in path.skip(1)) {
      node = node.children[index];
    }
    return node;
  }

  Future<void> _toggleBookmarkCurrentPage() async {
    if (!hasDocument || busy) return;
    final existingPath = _findOutlinePathForPage(outline, page);
    if (existingPath != null) {
      await editOutline('delete', path: existingPath, quick: true);
      return;
    }
    // The heading of the page is the name, so nothing has to be typed.
    String? title;
    final opened = revision, current = page;
    try {
      final text = await controller.document
          .readText(current)
          .timeout(const Duration(milliseconds: 800));
      title = headingOfPage(linesOfPage(text));
    } catch (_) {
      // A page without text has no heading.
    }
    if (!mounted || opened != revision) return;
    await editOutline(
      'add',
      initial: title ?? 'Page $current',
      quick: true,
      onPage: current,
    );
  }

  // ---------------------------------------------------------------------------
  // Many bookmarks at once
  // ---------------------------------------------------------------------------

  /// Asks whether to add [entries] to the bookmarks or to replace them.
  Future<void> _offerBookmarks(List<BookmarkEntry> entries) async {
    final number = countEntries(entries);
    final tree = _bookmarkTree;
    if (_savedTree == null) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => GlassDialog(
        title: Text('Add $number bookmark${number == 1 ? '' : 's'}?'),
        content: Text(
          '${entries.take(5).map((e) => '${e.title}  (page ${e.page})').join('\n')}'
          '${number > 5 ? '\n…' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          if (tree.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.pop(context, 'replace'),
              child: const Text('Replace all'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'add'),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    try {
      await _ensureEditable();
    } on UnsupportedError catch (error) {
      notice('${error.message} Nothing was changed.');
      return;
    } catch (_) {
      notice('The bookmarks of this PDF cannot be changed safely.');
      return;
    }
    if (!mounted) return;
    var next = 0;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    List<BookmarkNode> nodes(List<BookmarkEntry> entries) => [
      for (final entry in entries)
        BookmarkNode(
          id: '$_ReaderScreenState._newBookmark$stamp-${next++}',
          title: entry.title,
          payload: PdfOutlineNode(
            title: entry.title,
            dest: PdfDest(entry.page, PdfDestCommand.fit, null),
            children: const [],
          ),
          children: nodes(entry.children),
        ),
    ];
    _recordBookmarkUndo();
    _update(
      () => _showBookmarks([
        if (choice == 'add') ..._bookmarkTree,
        ...nodes(entries),
      ], _bookmarkOverrides),
    );
    _scheduleAutoSave();
    unawaited(_syncWindowTitle());
    notice(
      '$number bookmark${number == 1 ? '' : 's'} added.',
      actionLabel: 'Undo',
      onAction: _undoBookmarkMove,
    );
  }

  Future<void> _importBookmarks() async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Choose a text file with bookmarks',
        type: FileType.custom,
        allowedExtensions: const ['txt'],
      );
      if (file == null || !mounted) return;
      final entries = bookmarksFromText(
        utf8.decode(await file.readAsBytes(), allowMalformed: true),
        count,
      );
      if (!mounted) return;
      if (entries.isEmpty) {
        notice('That file has no bookmarks.');
        return;
      }
      await _offerBookmarks(entries);
    } on FormatException catch (error) {
      notice(
        'Nothing was added. ${error.message}',
        kind: ReadoraNotificationKind.warning,
      );
    } catch (_) {
      notice(
        'The file could not be read.',
        kind: ReadoraNotificationKind.error,
      );
    }
  }

  Future<void> _exportBookmarks() async {
    if (_bookmarkTree.isEmpty) {
      notice('This PDF has no bookmarks.');
      return;
    }
    List<BookmarkEntry> entries(List<BookmarkNode> nodes) => [
      for (final node in nodes)
        BookmarkEntry(
          node.title,
          _bookmarkOverrides[node.id] ?? node.payload.dest?.pageNumber ?? 1,
          entries(node.children),
        ),
    ];
    final base = name.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
    try {
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save the bookmarks as text',
        fileName: '$base bookmarks.txt',
        mimeType: 'text/plain',
        bytes: utf8.encode(bookmarksToText(entries(_bookmarkTree))),
      );
      if (saved == null) return;
      notice('Bookmarks exported.', kind: ReadoraNotificationKind.success);
    } catch (_) {
      notice(
        'The bookmarks could not be exported.',
        kind: ReadoraNotificationKind.error,
      );
    }
  }

  /// Reads the text of all pages and offers the headings as bookmarks.
  Future<void> _bookmarkHeadings() async {
    if (!controller.isReady || busy) return;
    final document = controller.document;
    final reading = revision;
    var cancelled = false;
    final progress = _notifications.notify(
      message: 'Looking for headings…',
      kind: ReadoraNotificationKind.progress,
      actionLabel: 'Cancel',
      onAction: () => cancelled = true,
    );
    final pages = <List<TextLine>>[];
    final reader = _pageReader(document);
    try {
      for (var page = 1; page <= document.pages.length; page++) {
        pages.add(linesOfPage(await reader.text(page)));
        if (cancelled || !mounted || reading != revision) return;
      }
    } catch (_) {
      notice('The text of this PDF could not be read.');
      return;
    } finally {
      unawaited(reader.close());
      _notifications.dismissById(progress);
    }
    final entries = await Isolate.run(() => findHeadings(pages));
    if (!mounted || reading != revision) return;
    if (entries.isEmpty) {
      notice(
        pages.every((lines) => lines.isEmpty)
            ? 'This PDF has no text, only pictures of it.'
            : 'No headings were found.',
      );
      return;
    }
    await _offerBookmarks(entries);
  }
}
