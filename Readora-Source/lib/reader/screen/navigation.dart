part of '../../main.dart';

/// Moving through the pages: places, zoom, rotation, search, margins and auto-scroll.
extension _ScreenNavigation on _ReaderScreenState {
  ReadingDestination currentDestination() {
    if (!controller.isReady || _openingViewer) {
      return _pendingRestore ??
          ReadingDestination(page: page, x: 0, y: 0, zoom: 1);
    }
    try {
      final visible = controller.visibleRect;
      final z = controller.currentZoom;
      return ReadingDestination(
        page: controller.pageNumber ?? page,
        x: visible.left.isFinite ? visible.left : 0,
        y: visible.top.isFinite ? visible.top : 0,
        zoom: (z.isFinite && z > 0) ? z : 1,
      );
    } catch (_) {
      return ReadingDestination(
        page: controller.pageNumber ?? page,
        x: 0,
        y: 0,
        zoom: 1,
      );
    }
  }

  void _onViewportChanged() {
    if (controller.isReady) {
      final nextZoom = (controller.currentZoom * 100).round().clamp(10, 1000);
      _zoomPercent = nextZoom;
      _rememberPlace();
    }
    if (_restoring ||
        _openingViewer ||
        documentId == null ||
        !controller.isReady) {
      return;
    }
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 700), _persistState);
  }

  DocumentView get _view => DocumentView(
    filters: _ownFilters ? _readingFilters : null,
    twoPages: _twoPages,
    crop: _crop,
  );

  void _showView(DocumentView view) {
    _ownFilters = view.filters != null;
    _readingFilters = view.filters ?? _lastFilters;
    _twoPages = view.twoPages;
    _crop = view.crop;
  }

  Future<void> _persistView() async {
    final id = documentId;
    if (id == null) return;
    final view = (id, _view.encode());
    if (view == _storedView) return;
    _storedView = view;
    try {
      await database.setSetting(DocumentView.settingKey(id), view.$2);
    } catch (_) {
      _storedView = null;
    }
  }

  Future<void> _persistState() async {
    final id = documentId;
    if (id == null || _openingViewer || !controller.isReady) {
      return;
    }
    try {
      await database.saveState(
        id,
        currentDestination(),
        history,
        fitMode: viewMode.name,
        singlePage: singlePage,
        rotation: rotationQuarterTurns,
      );
      await _persistView();
    } catch (_) {
      notice('Reading position could not be saved.');
    }
  }

  Future<void> restoreDestination(ReadingDestination target) async {
    if (!controller.isReady) return;
    final clampedPage = target.page.clamp(1, controller.pageCount);
    _restoring = true;
    try {
      await controller.goToPage(
        pageNumber: clampedPage,
        duration: Duration.zero,
      );
      if (target.x > 0 || target.y > 0) {
        await controller.goToPosition(
          documentOffset: Offset(target.x, target.y),
          zoom: target.zoom,
          duration: Duration.zero,
        );
        if (controller.pageNumber != null &&
            controller.pageNumber != clampedPage) {
          await controller.goToPage(
            pageNumber: clampedPage,
            duration: Duration.zero,
          );
        }
      }
    } finally {
      _restoring = false;
    }
    final resolvedPage = controller.pageNumber ?? clampedPage;
    final resolvedZoom = (controller.currentZoom * 100).round().clamp(10, 1000);
    if (mounted) {
      _update(() {
        page = resolvedPage;
        _zoomPercent = resolvedZoom;
        _activeSession?.page = resolvedPage;
        _activeSession?.zoomPercent = resolvedZoom;
      });
    }
    _snapshotCurrentIntoSession();
    await _persistState();
  }

  Future<void> setViewMode(ReaderViewMode mode) async {
    if (_saysLocked()) return;
    _crop = null;
    if (mode == viewMode) return;
    _update(() => viewMode = mode);
    if (mode == ReaderViewMode.actualSize && controller.isReady) {
      try {
        await controller.goToPosition(
          documentOffset: controller.visibleRect.topLeft,
          zoom: 1,
          duration: Duration.zero,
        );
      } catch (_) {
        // Keep the current viewport if native zoom cannot be applied.
      }
    }
    await _persistState();
  }

  Future<void> togglePaging() async {
    _update(() => singlePage = !singlePage);
    await _persistState();
  }

  Future<void> _toggleTwoPages() async {
    if (!hasDocument) return;
    final current = page;
    _update(() {
      _twoPages = !_twoPages;
      _crop = null;
    });
    await _persistView();
    // The pages have other places once the viewer is built again.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !controller.isReady) return;
    await controller.goToPage(pageNumber: current, duration: Duration.zero);
  }

  /// Goes one page on or back, or two when two are side by side.
  Future<void> _turnPage(bool forward) async {
    if (count < 1) return;
    var target = forward ? page + 1 : page - 1;
    if (_twoPages) {
      // The first page is alone, then an even page is on the left.
      final left = page.isOdd && page > 1 ? page - 1 : page;
      target = forward ? (left == 1 ? 2 : left + 2) : math.max(1, left - 2);
    }
    if (target < 1 || target > count || target == page) return;
    await goTo(target);
  }

  /// Shows what is below or above on the page, and turns the page at its end.
  Future<void> _turnScreen(bool forward) async {
    if (!controller.isReady) return;
    final pages = controller.layout.pageLayouts;
    if (page < 1 || page > pages.length) return;
    final rect = pages[page - 1];
    final shown = controller.visibleRect;
    final left = forward ? rect.bottom - shown.bottom : shown.top - rect.top;
    if (left <= 12) {
      await _turnPage(forward);
      return;
    }
    final step = math.min(left, shown.height * .9);
    await controller.goToPosition(
      documentOffset: Offset(shown.left, shown.top + (forward ? step : -step)),
      zoom: controller.currentZoom,
      duration: _calmly(const Duration(milliseconds: 120)),
    );
  }

  Future<void> goTo(int target, {bool record = true}) async {
    final currentPage = controller.isReady
        ? (controller.pageNumber ?? page)
        : page;
    if (!controller.isReady ||
        target < 1 ||
        target > (controller.pageCount > 0 ? controller.pageCount : count) ||
        target == currentPage) {
      return;
    }
    if (record) {
      history.record(currentDestination());
      _snapshotCurrentIntoSession();
    }
    _update(() {});
    if (_viewLocked) {
      await _goToPageLocked(target);
    } else {
      await controller.goToPage(
        pageNumber: target,
        duration: _calmly(const Duration(milliseconds: 200)),
      );
      await _applyCrop(target);
    }
    final nextPage = controller.pageNumber ?? target;
    if (mounted) {
      _update(() {
        page = nextPage;
        _activeSession?.page = nextPage;
      });
    }
    _snapshotCurrentIntoSession();
    unawaited(_persistState());
  }

  Future<void> navigateBack() async {
    if (!controller.isReady) return;
    final target = history.goBack(currentDestination());
    if (target != null) {
      await restoreDestination(target);
    } else if (mounted) {
      _update(() {});
    }
  }

  Future<void> navigateForward() async {
    if (!controller.isReady) return;
    final target = history.goForward(currentDestination());
    if (target != null) {
      await restoreDestination(target);
    } else if (mounted) {
      _update(() {});
    }
  }

  void startSearch(String query) {
    if (!controller.isReady) return;
    if (query.trim().isEmpty) {
      searcher.resetTextSearch();
      return;
    }
    history.record(currentDestination());
    _snapshotCurrentIntoSession();
    searcher.startTextSearch(
      query.trim(),
      caseInsensitive: !_searchCaseSensitive,
    );
    _update(() {});
    unawaited(_persistState());
  }

  Future<void> searchStep(bool next) async {
    if (!searcher.hasMatches) return;
    history.record(currentDestination());
    _snapshotCurrentIntoSession();
    if (next) {
      await searcher.goToNextMatch();
    } else {
      await searcher.goToPrevMatch();
    }
    if (mounted) {
      _update(() {
        page = controller.pageNumber ?? page;
        _activeSession?.page = page;
      });
    }
    _snapshotCurrentIntoSession();
    unawaited(_persistState());
  }

  Future<void> _applyRotation(int nextQuarterTurns) async {
    if (!hasDocument || _saysLocked()) return;
    final normalized = ((nextQuarterTurns % 4) + 4) % 4;
    if (normalized == rotationQuarterTurns) return;
    final preserved = currentDestination();
    _update(() => rotationQuarterTurns = normalized);
    // Preserve current page & zoom after RotatedBox swaps layout constraints.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && controller.isReady) {
        unawaited(
          controller.goToPage(
            pageNumber: preserved.page.clamp(1, controller.pageCount),
            duration: Duration.zero,
          ),
        );
      }
    });
    await _persistState();
  }

  Future<void> rotateClockwise() => _applyRotation(rotationQuarterTurns + 1);

  Future<void> rotateCounterclockwise() =>
      _applyRotation(rotationQuarterTurns + 3);

  Future<void> resetRotation() => _applyRotation(0);

  Future<void> _resetZoom() async {
    if (!controller.isReady || _saysLocked()) return;
    await setViewMode(ReaderViewMode.fitWidth);
    try {
      await controller.goToPage(pageNumber: page, duration: Duration.zero);
    } catch (_) {
      // Keep viewport if controller cannot jump.
    }
    if (mounted) _update(() {});
  }

  Future<void> _zoom(bool zoomIn) async {
    if (!controller.isReady || _saysLocked()) return;
    if (zoomIn) {
      await controller.zoomUp();
    } else {
      await controller.zoomDown();
    }
    if (mounted) _update(() {});
  }

  Future<void> jumpToPage() async {
    if (!controller.isReady || count < 1) return;
    final field = TextEditingController(text: '$page');
    void submit(BuildContext dialogContext) {
      final value = int.tryParse(field.text.trim());
      if (value != null) Navigator.pop(dialogContext, value);
    }

    final result = await showDialog<int>(
      context: context,
      builder: (dialogContext) => GlassDialog(
        title: const Text('Go to page'),
        content: TextField(
          controller: field,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: 'Page (1-$count)'),
          onSubmitted: (_) => submit(dialogContext),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => submit(dialogContext),
            child: const Text('Go'),
          ),
        ],
      ),
    );
    _disposeLater(field);
    if (result != null) await goTo(result.clamp(1, count));
  }

  // ---------------------------------------------------------------------------
  // Pages, margins, auto-scroll, printing and the screen
  // ---------------------------------------------------------------------------

  Future<void> _showThumbnails() async {
    if (!controller.isReady) return;
    final chosen = await showPageThumbnails(
      context,
      controller.document,
      controller.pageNumber ?? page,
    );
    if (chosen != null && mounted) await goTo(chosen);
  }

  Future<void> _toggleCrop() async {
    if (!controller.isReady || _saysLocked()) return;
    final current = controller.pageNumber ?? page;
    if (_crop != null) {
      _update(() => _crop = null);
      await controller.goTo(
        controller.calcMatrixFitWidthForPage(pageNumber: current),
      );
      await _persistView();
      return;
    }
    final measuring = revision;
    final ContentWidth? content;
    try {
      content = await measureContent(controller.document, current);
    } catch (_) {
      notice('The margins could not be measured.');
      return;
    }
    if (!mounted || measuring != revision) return;
    if (content == null) {
      notice('These pages have no wide margins.');
      return;
    }
    _update(() {
      _crop = content;
      _twoPages = false;
    });
    await WidgetsBinding.instance.endOfFrame;
    await _applyCrop();
    await _persistView();
  }

  /// Zooms to the content between the margins, at the top of [target] or where the reader is.
  Future<void> _applyCrop([int? target]) async {
    final crop = _crop;
    if (crop == null || !mounted || !controller.isReady) return;
    final pages = controller.layout.pageLayouts;
    final number = (target ?? controller.pageNumber ?? page).clamp(
      1,
      pages.length,
    );
    final rect = pages[number - 1];
    await controller.goToPosition(
      documentOffset: Offset(
        rect.left + rect.width * crop.left,
        target != null ? rect.top : controller.visibleRect.top,
      ),
      zoom: controller.viewSize.width / (rect.width * (crop.right - crop.left)),
    );
  }

  Future<void> _toggleAutoScroll() async {
    if (_autoScrolling) {
      _update(() => _autoScrolling = false);
      return;
    }
    if (singlePage) {
      notice('Auto-scroll needs single page mode off, so that is off now.');
      await togglePaging();
      if (!mounted) return;
    }
    _update(() => _autoScrolling = true);
  }

  void _setAutoScrollSpeed(double speed) {
    _update(() => _autoScrollSpeed = speed);
    unawaited(
      database
          .setSetting('auto_scroll_speed', speed.toStringAsFixed(1))
          .catchError((_) {}),
    );
  }

  Future<void> _print() async {
    final path = localPath;
    if (!controller.isReady || path == null || busy) return;
    final document = controller.document;
    if (document.permissions?.allowsPrinting == false) {
      notice('This PDF does not allow printing.');
      return;
    }
    await _settleSaves();
    String? progress;
    try {
      if (Platform.isAndroid) {
        if (_password.isNotEmpty) {
          notice('Android cannot print PDFs that have a password.');
          return;
        }
        await const AndroidDocuments().printPdf(path, name);
        return;
      }
      final job = await askPrinter(
        await windowManager.getId(),
        document.pages.length,
      );
      if (job == null) return;
      var cancelled = false;
      progress = _notifications.notify(
        message: 'Printing "$name"…',
        kind: ReadoraNotificationKind.progress,
        actionLabel: 'Cancel',
        onAction: () => cancelled = true,
      );
      await printPages(
        document,
        job,
        name,
        onPage: (_) => !cancelled && mounted,
      );
      notice(cancelled ? 'Printing was cancelled.' : 'Sent to the printer.');
    } catch (error) {
      notice(
        'Printing did not work: ${error is RemoteError ? _workerMessage(error) : error}',
        kind: ReadoraNotificationKind.error,
      );
    } finally {
      if (progress != null) _notifications.dismissById(progress);
    }
  }

  /// Tells Android when the screen has to stay on: while a PDF is open, if the reader wants that,
  /// and always while it scrolls by itself.
  void _updateScreen() {
    if (!Platform.isAndroid) return;
    final on = hasDocument && (_keepScreenOn || _autoScrolling);
    if (on == _screenKeptOn) return;
    _screenKeptOn = on;
    unawaited(
      const AndroidDocuments().keepScreenOn(on).catchError((_) {
        // The screen then goes off as usual.
      }),
    );
  }
}
