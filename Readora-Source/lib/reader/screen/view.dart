part of '../../main.dart';

/// What the reader and the library look like, and the keys.
extension _ScreenView on _ReaderScreenState {
  Color _canvasColor(BuildContext context) =>
      Theme.of(context).scaffoldBackgroundColor;

  /// The color around the pages.
  Color _around(BuildContext context) => Look.backdrop.value.isNotEmpty
      ? Colors.transparent
      : Look.canvas.value >= 0
      ? Color(0xFF000000 | Look.canvas.value)
      : _canvasColor(context);

  /// What lies behind the pages when the person chose a picture.
  Widget _backdrop(BuildContext context) => Image.file(
    File(Look.backdrop.value),
    fit: BoxFit.cover,
    cacheWidth:
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .ceil(),
    gaplessPlayback: true,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );

  Widget _buildViewer(BuildContext context) {
    if (_restoringTabs || _viewerClosed) {
      _viewer = null;
      return const SizedBox.expand();
    }
    final builtFor = (
      documentId,
      revision,
      localPath,
      viewMode,
      singlePage,
      markupController.active,
      markupController.isDrawingToolActive,
      _around(context),
      PageLook.key,
      Look.gesture('double'),
      _imageBytes,
      _prefs.effort,
      _asleep,
      _crop != null,
      _twoPages,
      _viewLocked,
    );
    final night = _isNight(context);
    final shown = (_night = night, _shownFilters).$2;
    if (_shownLook != shown.code) {
      final first = _shownLook.isEmpty;
      _shownLook = shown.code;
      if (!first && (Look.keepPictures.value || Look.keepDarkPages.value)) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _drawPagesAgain());
      }
    }
    if (_viewer == null || _viewerFor != builtFor) {
      _viewerFor = builtFor;
      _viewer = _createViewer(context);
    }
    return Semantics(
      container: true,
      label: tr('Page $page of $count'),
      value: _spokenPage,
      child: ReadingFilter(settings: shown, child: _viewer),
    );
  }

  /// For what reads many pages that aren't shown.
  PageReader _pageReader(PdfDocument document) => PageReader(
    document,
    path: _isLarge() ? localPath : null,
    password: _passwords[documentId ?? name],
  );

  bool _isLarge() {
    final path = localPath;
    if (path == null) return false;
    try {
      return File(path).lengthSync() > 30 << 20;
    } on FileSystemException {
      return false;
    }
  }

  Widget _createViewer(BuildContext context) {
    final effort = _prefs.effort;
    return RepaintBoundary(
      key: _pageKey,
      child: PdfViewer(
        localPath != null
            ? _fileRef(localPath!)
            : PdfDocumentRefData(
                bytes!,
                sourceName: '$name-$revision',
                passwordProvider: _passwordProvider(),
              ),
        key: ValueKey('${documentId ?? name}-$revision'),
        initialPageNumber: page,
        controller: controller,
        params: PdfViewerParams(
          backgroundColor: _around(context),
          pageDropShadow: PageLook.shadow
              ? BoxShadow(
                  color: Colors.black.withValues(alpha: .16),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                )
              : null,
          layoutStrategy: _twoPages
              ? FacingPagesLayout(
                  margin: PageLook.gap,
                  fitMode: viewMode.fitMode,
                )
              : SequentialPagesLayout(
                  scrollDirection: Look.sideways.value
                      ? Axis.horizontal
                      : Axis.vertical,
                  spacing: PageLook.gap,
                  margin: PageLook.gap,
                  fitMode: Look.sideways.value
                      ? PdfFitMode.fit
                      : viewMode.fitMode,
                ),
          onKey: _onViewerKey,
          paging: _paged ? const PdfPaging() : null,
          panAxis: _crop != null || _viewLocked
              ? PanAxis.vertical
              : PanAxis.free,
          errorBannerBuilder: _viewerError,
          customizeContextMenuItems: _addMarkActions,
          panEnabled: !markupController.isDrawingToolActive,
          scaleEnabled: !markupController.isDrawingToolActive && !_viewLocked,
          limitRenderingCache: true,
          maxImageBytesCachedOnMemory: _imageBytes,
          isVisible: !_asleep,
          verticalCacheExtent: effort.screensAhead,
          behaviorControlParams: PdfViewerBehaviorControlParams(
            partialImageLoadingDelay: effort.settle,
            // Measuring thousands of pages takes longer than showing the one that is read.
            loadPageDimensionsOnDemand: _isLarge(),
          ),
          onViewSizeChanged: _keepPlace,
          loadingBannerBuilder: _loadingPage,
          linkHandlerParams: PdfLinkHandlerParams(
            onLinkTap: (link) {
              if (!controller.isReady) return;
              final dest = link.dest;
              if (link.url case final url? when dest == null) {
                unawaited(_openLink(url));
                return;
              }
              if (dest != null) {
                final targetPage = dest.pageNumber;
                final currentPage = controller.pageNumber ?? page;
                if (targetPage != currentPage) {
                  history.record(currentDestination());
                  _snapshotCurrentIntoSession();
                }
                unawaited(
                  controller.goToDest(dest).then((_) {
                    if (mounted) {
                      _update(() {
                        page = controller.pageNumber ?? targetPage;
                        _activeSession?.page = page;
                      });
                    }
                    _snapshotCurrentIntoSession();
                    unawaited(_persistState());
                  }),
                );
              }
            },
          ),
          onGeneralTap: (context, controller, details) {
            if (details.type == PdfViewerGeneralTapType.doubleTap &&
                !markupController.active &&
                Look.gesture('double') == 'column') {
              unawaited(_zoomToColumn(details.documentPosition));
              return true;
            }
            if (details.type == PdfViewerGeneralTapType.tap &&
                !markupController.active) {
              final mark = _markAtPosition(details.documentPosition);
              if (mark?.kind == MarkKind.note) {
                unawaited(_editNote(mark!));
                return true;
              }
              if (mark != null &&
                  mark.kind != MarkKind.drawing &&
                  !_activeReadOnly &&
                  localPath != null) {
                unawaited(_chooseMark(mark));
                return true;
              }
              final field = _fieldAt(details.documentPosition);
              if (field != null) {
                unawaited(_fillForm(field.name));
                return true;
              }
            }
            if (!Platform.isAndroid) return false;
            if (details.type != PdfViewerGeneralTapType.tap) return false;
            if (details.tapOn == PdfViewerPart.selectedText) return false;
            if (markupController.active) return false;
            unawaited(_handleAndroidCanvasTap());
            return true;
          },
          pagePaintCallbacks: [
            if (Look.keepPictures.value || Look.keepDarkPages.value)
              (canvas, pageRect, pdfPage) {
                if (_shownFilters.pictureMatrix() case final matrix?) {
                  _keptPictures.paint(canvas, pageRect, pdfPage, matrix);
                }
              },
            (canvas, pageRect, pdfPage) => PageLook.paint(
              canvas,
              pageRect,
              pdfPage.pageNumber,
              _around(this.context),
              redraw: _drawPagesAgain,
            ),
            searcher.paint,
            (canvas, pageRect, pdfPage) =>
                paintMarks(canvas, pageRect, pdfPage, _marks),
            (canvas, pageRect, pdfPage) =>
                paintPageMarkup(canvas, pageRect, pdfPage, markupController),
          ],
          pageOverlaysBuilder: (context, pageRect, pdfPage) {
            if (!markupController.active) {
              return _markOverlays(pageRect, pdfPage);
            }
            return [
              Positioned.fill(
                child: MarkupPageOverlay(
                  page: pdfPage,
                  pageRect: pageRect,
                  controller: markupController,
                ),
              ),
            ];
          },
          onViewerReady: (document, controller) async {
            if (!mounted || document != controller.document) {
              return;
            }
            // First the page, then the bookmarks and the marks.
            final elapsed = _openStopwatch?.elapsedMilliseconds;
            _openStopwatch?.stop();
            _openStopwatch = null;
            if (elapsed != null) _prefs.addSpeed(kAppVersion, open: elapsed);
            try {
              _update(() {
                count = controller.pageCount;
                _lastOpenDurationMs = elapsed ?? _lastOpenDurationMs;
                _activeSession?.count = controller.pageCount;
                _activeSession?.openDurationMs = _lastOpenDurationMs;
              });
              final restore = _pendingRestore;
              _pendingRestore = null;
              if (restore != null) {
                await restoreDestination(restore);
              }
            } finally {
              _openingViewer = false;
            }
            _keepDocuments();
            unawaited(_lookForScan());
            if (Look.startFull.value && !_startedFull && !immersive) {
              unawaited(toggleImmersive());
            }
            _startedFull = true;
            _pageWatch
              ..reset()
              ..start();
            final loaded = await document.loadOutline();
            if (!mounted || document != controller.document) return;
            _update(() {
              _savedShape = outlineShape(loaded);
              // After a tab change the ids stay, so that undo does too.
              if (_savedTree == null || !sameBookmarks(_savedTree!, loaded)) {
                _savedTree = _buildBookmarkTree(loaded);
                _bookmarkUndoStack.clear();
                _bookmarkRedoStack.clear();
                if (_pendingOutlineSteps.isEmpty) {
                  outline = loaded;
                  _bookmarkTree = _savedTree!;
                }
              }
              _takeUpWork(loaded);
            });
            unawaited(_loadMarks());
            if (documentId case final id? when _password.isEmpty) {
              unawaited(_covers.make(id, document).catchError((Object _) {}));
            }
            _scheduleAutoSave();
            unawaited(_rememberContent());
            _resumeSearch();
            unawaited(_describePage(page));
            if (!_settled.isCompleted) _settled.complete();
            await _persistState();
          },
          onPageChanged: (value) {
            if (mounted && value != null) {
              _pageTurned(page, value);
              _update(() {
                page = value;
                _activeSession?.page = value;
              });
            }
          },
        ),
      ),
    );
  }

  Widget _bookmarkPanel(
    _PanelBox box,
    BoxConstraints constraints,
    EdgeInsets safePadding,
  ) {
    final compact = !WorkspaceBreakpoints.isWide(constraints.maxWidth);
    return BookmarkPanel(
      key: ValueKey('outline-${documentId ?? name}'),
      outline: outline,
      bookmarkTree: _bookmarkTree,
      currentPage: page,
      pageCount: count,
      busy: busy,
      dirty: _needsSaving,
      floating: box.width > 60,
      compact: compact,
      width: box.width,
      dock: PanelDock.floating,
      collapsed: layout.collapsed,
      fontScale: layout.bookmarkFontScale,
      destinationOverrides: _bookmarkOverrides,
      initialScrollOffset: layout.bookmarkScrollOffset,
      onScrollOffsetChanged: (offset) {
        layout = layout.copyWith(bookmarkScrollOffset: offset);
        unawaited(_persistLayout());
      },
      initialTreeState: _savedBookmarkTreeState,
      onTreeStateChanged: (state) => unawaited(_saveBookmarkTreeState(state)),
      onFontScaleChanged: (next) =>
          unawaited(_setLayout(layout.copyWith(bookmarkFontScale: next))),
      onPointerEnter: bookmarkAutoHide.onPointerEnter,
      onPointerExit: bookmarkAutoHide.onPointerExit,
      onInteraction: bookmarkAutoHide.onPanelInteraction,
      onMoveBookmarks: _moveBookmarks,
      onStructuralAction: _applyStructuralBookmarkAction,
      dragAndDropEnabled: _bookmarkDragEnabled,
      onToggleDragAndDrop: (next) => unawaited(_setBookmarkDragEnabled(next)),
      canUndoMove: _bookmarkUndoStack.isNotEmpty,
      canRedoMove: _bookmarkRedoStack.isNotEmpty,
      onUndoMove: _undoBookmarkMove,
      onRedoMove: _redoBookmarkMove,
      selectedIds: _selectedBookmarkIds,
      onSelectionChanged: (next) => _update(() => _selectedBookmarkIds = next),
      cutIds: _cutBookmarkIds,
      onCutIdsChanged: (next) => _update(() => _cutBookmarkIds = next),
      onInvalidMoveFeedback: notice,
      onNavigate: openOutline,
      onCommand: (action, path, title, stableId) => editOutline(
        action == 'renamed' ? 'rename' : action,
        path: path,
        initial: title,
        stableId: stableId,
        quick: action == 'renamed',
      ),
      onAdd: () => editOutline('add'),
      onClose: () async => _collapseBookmarkPanelToBubble(),
      onDock: (dock) => _setLayout(layout.copyWith(dock: dock)),
      onToggleCollapse: () =>
          _setLayout(layout.copyWith(collapsed: !layout.collapsed)),
      onMove: (delta) => _dragPanel(
        delta,
        constraints.biggest,
        box.width,
        box.height,
        safePadding,
      ),
      onMoveEnd: () => unawaited(_persistLayout()),
      onResizeEdge: (edge, delta) =>
          _resizePanelEdge(edge, delta, constraints.biggest, safePadding, box),
      onResizeEnd: () => unawaited(_persistLayout()),
    );
  }

  Widget _readerBody(BuildContext context) {
    final safePadding = MediaQuery.paddingOf(context);
    final isDarkTheme = Theme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = WorkspaceBreakpoints.isWide(constraints.maxWidth);
        final bubbleSize = wide
            ? GlassTokens.bubbleSize
            : GlassTokens.touchBubbleSize;
        final box = _panelBox(constraints, wide, safePadding);
        final inCleanReading = cleanReading.active;
        final toolbarVisible = !inCleanReading && toolbarVisibility.visible;
        final toolbarExpanded =
            toolbarVisible &&
            !layout.toolbarCollapsedToBubble &&
            !searchVisible;
        final toolbarBubbleVisible =
            toolbarVisible && layout.toolbarCollapsedToBubble && !searchVisible;
        final bookmarkOpen = !inCleanReading && panelVisible && box != null;
        final beside = bookmarkOpen && _panelBeside(constraints, wide);
        final bookmarkBubbleVisible = !inCleanReading && !panelVisible;

        final currentPageBookmarked =
            _findOutlinePathForPage(outline, page) != null ||
            _bookmarkOverrides.values.contains(page);

        final toolbarWidget = UnifiedReadingToolbar(
          wide: wide,
          dock: layout.toolbarDock,
          documentName: name,
          page: page,
          pageCount: count,
          zoomPercent: _shownZoom,
          canGoBack: history.back.isNotEmpty,
          canGoForward: history.forward.isNotEmpty,
          hasStagedBookmarkEdits: _needsSaving,
          currentPageBookmarked: currentPageBookmarked,
          panelVisible: panelVisible,
          searchVisible: searchVisible,
          markupActive: markupController.active,
          hasMarkupShapes: markupController.hasShapes,
          immersive: immersive,
          busy: busy,
          viewMode: viewMode,
          singlePage: _paged,
          rotationQuarterTurns: rotationQuarterTurns,
          glassMode: glassMode,
          isDarkTheme: isDarkTheme,
          toolbarAutoHideEnabled: toolbarVisibility.autoHideEnabled,
          bookmarkAutoHideEnabled: bookmarkAutoHide.autoHideEnabled,
          onBack: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(navigateBack());
          },
          onForward: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(navigateForward());
          },
          onPreviousPage: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_turnPage(false));
          },
          onNextPage: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_turnPage(true));
          },
          onJumpToPage: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(jumpToPage());
          },
          onZoomOut: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_zoom(false));
          },
          onZoomIn: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_zoom(true));
          },
          onResetZoom: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_resetZoom());
          },
          onSetViewMode: (mode) {
            toolbarVisibility.onToolbarInteraction();
            unawaited(setViewMode(mode));
          },
          onToggleSinglePage: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(togglePaging());
          },
          onRotateCw: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(rotateClockwise());
          },
          onRotateCcw: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(rotateCounterclockwise());
          },
          onResetRotation: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(resetRotation());
          },
          onToggleBookmarkCurrentPage: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_toggleBookmarkCurrentPage());
          },
          onToggleBookmarkPanel: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(togglePanel());
          },
          onToggleSearch: () {
            toolbarVisibility.onToolbarInteraction();
            _setSearchVisible(!searchVisible);
          },
          onToggleMarkup: () {
            toolbarVisibility.onToolbarInteraction();
            markupController.toggleActive();
          },
          onExportMarkupPdf: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(exportMarkupPdf());
          },
          onSaveAction: (value) async {
            toolbarVisibility.onToolbarInteraction();
            switch (value) {
              case 'save':
                await saveInPlace();
              case 'saveAs':
                if (Platform.isAndroid) {
                  await saveAndroidAs();
                } else {
                  await saveWindowsAs();
                }
              case 'copy':
                await saveCopy();
            }
          },
          onToggleImmersive: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(toggleImmersive());
          },
          onToggleTheme: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_toggleLightDarkTheme());
          },
          onToggleGlass: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(
              _setGlass(
                glassMode == GlassMode.blur ? GlassMode.solid : GlassMode.blur,
              ),
            );
          },
          onOpenToolbarAutoHideSettings: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_showAutoHideSettingsDialog());
          },
          onOpenBookmarkAutoHideSettings: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_showBookmarkAutoHideSettingsDialog());
          },
          onSetToolbarDock: (dock) {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_setLayout(layout.copyWith(toolbarDock: dock)));
          },
          onCollapseToBubble: () {
            unawaited(
              _setLayout(layout.copyWith(toolbarCollapsedToBubble: true)),
            );
          },
          onHideToolbar: toolbarVisibility.hide,
          onDragStart: () =>
              _startToolbarDrag(constraints.biggest, safePadding),
          onDragUpdate: (delta) =>
              _dragToolbar(delta, constraints.biggest, safePadding),
          onDragEnd: () => _endToolbarDrag(constraints.biggest, safePadding),
          explorerVisible: _explorerVisible,
          filterActive: !_shownFilters.isDefault,
          onNextMode: () {
            toolbarVisibility.onToolbarInteraction();
            _nextMode();
          },
          readOnly: _activeReadOnly,
          tools: _favoriteTools(),
          hidden: _prefs.hiddenTools,
          onAllTools: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_showAllTools());
          },
          onToggleExplorer: () {
            toolbarVisibility.onToolbarInteraction();
            _update(() => _explorerVisible = !_explorerVisible);
          },
          onOpenReadingFilters: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(_showReadingFiltersDialog());
          },
          onShowDocumentInfo: () {
            toolbarVisibility.onToolbarInteraction();
            _snapshotCurrentIntoSession();
            final session = _activeSession;
            if (session != null) {
              unawaited(showDocumentInfoDialog(context, session));
            }
          },
          onOpenNotificationHistory: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(showNotificationHistoryDialog(context, _notifications));
          },
          onOpenSettings: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(showSettings());
          },
          onMenuOpened: () => toolbarVisibility.setMenuOpen(true),
          onMenuClosed: () => toolbarVisibility.setMenuOpen(false),
          onScrollInteraction: toolbarVisibility.onToolbarInteraction,
          onShowAbout: () {
            toolbarVisibility.onToolbarInteraction();
            unawaited(showAboutReadora());
          },
          onCloseDocument: () => unawaited(closeDocument()),
        );

        Widget positionedToolbar() {
          final maxW = math.max(
            200.0,
            constraints.maxWidth - GlassTokens.margin * 2,
          );
          final maxH = math.max(
            200.0,
            constraints.maxHeight -
                safePadding.top -
                safePadding.bottom -
                GlassTokens.margin * 2,
          );

          Widget wrapped = ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
            child: toolbarWidget,
          );
          if (!Platform.isAndroid) {
            wrapped = MouseRegion(
              opaque: false,
              onEnter: (_) => toolbarVisibility.onEdgeHoverEnter(),
              onExit: (_) => toolbarVisibility.onToolbarMouseExit(),
              child: wrapped,
            );
          }

          final animated = IgnorePointer(
            ignoring: !toolbarExpanded,
            child: AnimatedOpacity(
              opacity: toolbarExpanded ? 1 : 0,
              duration: _calmly(GlassTokens.reveal),
              curve: Curves.easeOut,
              child: wrapped,
            ),
          );

          switch (layout.toolbarDock) {
            case ToolbarDock.top:
              return Positioned(
                left: GlassTokens.margin,
                right: GlassTokens.margin,
                top: safePadding.top + 8,
                child: Center(child: animated),
              );
            case ToolbarDock.bottom:
              return Positioned(
                left: GlassTokens.margin,
                right: GlassTokens.margin,
                bottom: safePadding.bottom + 10,
                child: Center(child: animated),
              );
            case ToolbarDock.left:
              return Positioned(
                left: GlassTokens.margin,
                top: safePadding.top + GlassTokens.margin,
                bottom: safePadding.bottom + GlassTokens.margin,
                child: Center(child: animated),
              );
            case ToolbarDock.right:
              return Positioned(
                right: GlassTokens.margin,
                top: safePadding.top + GlassTokens.margin,
                bottom: safePadding.bottom + GlassTokens.margin,
                child: Center(child: animated),
              );
            case ToolbarDock.floating:
              final top = layout.toolbarFloatingY
                  .clamp(
                    safePadding.top + GlassTokens.margin,
                    math.max(
                      safePadding.top + GlassTokens.margin,
                      constraints.maxHeight - safePadding.bottom - 64,
                    ),
                  )
                  .toDouble();
              if (!wide) {
                return Positioned(
                  left: GlassTokens.margin,
                  right: GlassTokens.margin,
                  top: top,
                  child: Center(child: animated),
                );
              }
              final minRightSpace = math.min(280.0, maxW * 0.45);
              final left = layout.toolbarFloatingX
                  .clamp(
                    GlassTokens.margin,
                    math.max(
                      GlassTokens.margin,
                      constraints.maxWidth - minRightSpace,
                    ),
                  )
                  .toDouble();
              return Positioned(
                left: left,
                right: GlassTokens.margin,
                top: top,
                child: Align(alignment: Alignment.topLeft, child: animated),
              );
          }
        }

        Widget buildWindowsEdgeHoverReveal() {
          void enter(_) => toolbarVisibility.onEdgeHoverEnter();
          switch (layout.toolbarDock) {
            case ToolbarDock.bottom:
              return Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 24,
                child: MouseRegion(
                  opaque: false,
                  onEnter: enter,
                  child: const SizedBox.expand(),
                ),
              );
            case ToolbarDock.left:
              return Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 24,
                child: MouseRegion(
                  opaque: false,
                  onEnter: enter,
                  child: const SizedBox.expand(),
                ),
              );
            case ToolbarDock.right:
              return Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 24,
                child: MouseRegion(
                  opaque: false,
                  onEnter: enter,
                  child: const SizedBox.expand(),
                ),
              );
            case ToolbarDock.top:
            case ToolbarDock.floating:
              return Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 24,
                child: MouseRegion(
                  opaque: false,
                  onEnter: enter,
                  child: const SizedBox.expand(),
                ),
              );
          }
        }

        Widget buildRevealTarget() {
          final handle = TopToolbarRevealTarget(
            autoHideEnabled: toolbarVisibility.autoHideEnabled,
            verticalBar: layout.toolbarDock.isVertical,
            onTap: () {
              if (layout.toolbarCollapsedToBubble &&
                  !toolbarVisibility.visible) {
                toolbarVisibility.reveal();
              } else {
                toolbarVisibility.toggleManualVisibility();
              }
            },
            onDisableAutoHide: () {
              unawaited(
                _saveToolbarSettings(false, toolbarVisibility.autoHideDelay),
              );
              toolbarVisibility.reveal();
              notice('Toolbar auto-hide turned off.');
            },
            onOpenSettings: () {
              toolbarVisibility.reveal();
              unawaited(showSettings());
            },
          );
          switch (layout.toolbarDock) {
            case ToolbarDock.bottom:
              return Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: handle,
                  ),
                ),
              );
            case ToolbarDock.left:
              return Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: SafeArea(
                  right: false,
                  child: Align(alignment: Alignment.centerLeft, child: handle),
                ),
              );
            case ToolbarDock.right:
              return Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: SafeArea(
                  left: false,
                  child: Align(alignment: Alignment.centerRight, child: handle),
                ),
              );
            case ToolbarDock.top:
            case ToolbarDock.floating:
              return Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: SafeArea(
                  bottom: false,
                  child: Align(alignment: Alignment.topCenter, child: handle),
                ),
              );
          }
        }

        // Compute clamped independent bubble coordinates + visual collision avoidance.
        final toolbarBubblePos = FloatingGeometry.clampBubble(
          x: layout.toolbarBubbleX,
          y: layout.toolbarBubbleY,
          viewportWidth: constraints.maxWidth,
          viewportHeight: constraints.maxHeight,
          bubbleSize: bubbleSize,
          safeTop: safePadding.top,
          safeBottom: safePadding.bottom,
        );
        final rawBookmarkBubblePos = FloatingGeometry.clampBubble(
          x: layout.bookmarkBubbleX,
          y: layout.bookmarkBubbleY,
          viewportWidth: constraints.maxWidth,
          viewportHeight: constraints.maxHeight,
          bubbleSize: bubbleSize,
          safeTop: safePadding.top,
          safeBottom: safePadding.bottom,
        );
        final bookmarkBubblePos = toolbarBubbleVisible
            ? FloatingGeometry.avoidBubbleOverlap(
                primary: toolbarBubblePos,
                secondary: rawBookmarkBubblePos,
                viewportHeight: constraints.maxHeight,
                bubbleSize: bubbleSize,
                safeTop: safePadding.top,
                safeBottom: safePadding.bottom,
              )
            : rawBookmarkBubblePos;

        return Stack(
          children: [
            if (Look.backdrop.value.isNotEmpty)
              Positioned.fill(child: _backdrop(context)),

            // Rotates ONLY the PDF display; application chrome stays upright.
            Positioned.fill(
              left: beside ? box.left + box.width + GlassTokens.margin : 0,
              child: RotatedBox(
                quarterTurns: rotationQuarterTurns,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildViewer(context),
                    if (_turning case (final image, final forward, final turn))
                      IgnorePointer(
                        child: ReadingFilter(
                          settings: _shownFilters,
                          child: PaperTurn(
                            key: ValueKey(turn),
                            image: image,
                            forward: forward,
                            onDone: () {
                              if (_turning?.$3 == turn) {
                                _update(() => _turning = null);
                              }
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),

            if (Look.darkEdges.value > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        radius: 1.05,
                        stops: const [.45, 1],
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(
                            alpha: Look.darkEdges.value * .9,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            if (!markupController.active)
              Positioned.fill(
                child: ReaderGestures(
                  onSlide: _slide,
                  onAction: _gesture,
                  atTop: _isAtTop,
                ),
              ),

            if (count > 0 && !markupController.isDrawingToolActive)
              Positioned(
                right: 0,
                bottom: 0,
                left: Look.sideways.value ? 0 : null,
                top: Look.sideways.value ? null : safePadding.top,
                width: Look.sideways.value ? null : PageScrollbar.reach,
                height: Look.sideways.value ? PageScrollbar.reach : null,
                child: PageScrollbar(
                  controller: controller,
                  shown: ScrollbarShown.fromName(Look.scrollbar.value),
                  horizontal: Look.sideways.value,
                ),
              ),

            if (Look.progressLine.value && count > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 2.5,
                child: IgnorePointer(
                  child: LinearProgressIndicator(
                    value: page / count,
                    minHeight: 2.5,
                    backgroundColor: Colors.transparent,
                  ),
                ),
              ),

            if ((immersive || inCleanReading) &&
                (Look.clock.value || Look.chapterName.value))
              Positioned(
                left: 10,
                right: 10,
                top:
                    safePadding.top +
                    (_toolbarOccupiesTopBand ? 66 + _barExtra : 6),
                child: ReadingInfo(
                  chapter: Look.chapterName.value ? _chapter : '',
                  page: '$page / $count',
                ),
              ),

            if (Look.quickRow.value && toolbarExpanded && !_autoScrolling)
              if (_recentTools() case final recent when recent.isNotEmpty)
                Positioned(
                  left: Look.leftHanded.value ? 12 : null,
                  right: Look.leftHanded.value ? null : 12,
                  bottom: safePadding.bottom + 60,
                  child: GlassSurface(
                    tier: GlassTier.clear,
                    borderRadius: 14,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final tool in recent)
                          TextButton(
                            onPressed: tool.onSelected,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 104),
                              child: Text(
                                tool.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

            if (_autoScrolling)
              Positioned(
                left: 0,
                right: 0,
                bottom: safePadding.bottom + 84,
                child: Center(
                  child: AutoScrollBar(
                    controller: controller,
                    speed: _autoScrollSpeed,
                    onSpeed: _setAutoScrollSpeed,
                    onClose: () => _update(() => _autoScrolling = false),
                  ),
                ),
              ),

            if (_readAloud case final reading?)
              Positioned(
                left: 8,
                right: 8,
                bottom: safePadding.bottom + (_autoScrolling ? 136 : 84),
                child: Center(
                  child: ReadAloudBar(
                    reading: reading,
                    onRate: _setReadingRate,
                    onClose: () => _update(_stopReading),
                  ),
                ),
              ),

            if (!inCleanReading && toolbarVisibility.visible)
              if (_timeLeftText case final text?)
                Positioned(
                  left: Look.leftHanded.value ? null : 12,
                  right: Look.leftHanded.value ? 12 : null,
                  // Above the tabs.
                  bottom: safePadding.bottom + 60,
                  child: IgnorePointer(
                    child: GlassSurface(
                      tier: GlassTier.clear,
                      borderRadius: 12,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(text, style: const TextStyle(fontSize: 11.5)),
                    ),
                  ),
                ),

            // Outside-click dismissal barrier when floating bookmark panel is open.
            if (bookmarkOpen && !beside)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _collapseBookmarkPanelToBubble,
                ),
              ),

            // Floating resizable bookmark panel.
            if (bookmarkOpen)
              Positioned(
                left: box.left,
                top: box.top,
                width: box.width,
                height: box.height,
                child: _bookmarkPanel(box, constraints, safePadding),
              ),

            // Independent floating Bookmark Bubble (when panel is collapsed/closed).
            if (bookmarkBubbleVisible)
              Positioned(
                left: bookmarkBubblePos.x,
                top: bookmarkBubblePos.y,
                child: GestureDetector(
                  onPanUpdate: (details) => _dragBookmarkBubble(
                    details.delta,
                    constraints.biggest,
                    bubbleSize,
                    safePadding,
                  ),
                  onPanEnd: (_) => _endBookmarkBubbleDrag(
                    constraints.biggest,
                    bubbleSize,
                    safePadding,
                  ),
                  child: GlassBubble(
                    icon: Icons.bookmarks_outlined,
                    tooltip: Platform.isAndroid
                        ? 'Open bookmarks · Drag to move'
                        : 'Open bookmarks (Shift+B) · Drag to move',
                    size: bubbleSize,
                    showIndicatorDot: outline.isNotEmpty,
                    onTap: _openBookmarkPanelFromBubble,
                  ),
                ),
              ),

            // Windows dock-edge hover reveal zone when toolbar is auto-hidden.
            if (!Platform.isAndroid &&
                !inCleanReading &&
                !toolbarVisibility.visible &&
                !searchVisible)
              buildWindowsEdgeHoverReveal(),

            // Single movable, dockable, floating reading toolbar.
            positionedToolbar(),

            // Multi-document Tab Bar / Android Switcher Pill (Tab Mode).
            if (!inCleanReading &&
                _sessions.isNotEmpty &&
                (_sessions.length > 1 ||
                    (Platform.isWindows &&
                        _workspaceMode == WorkspaceMode.tabs)))
              Positioned(
                left: GlassTokens.margin,
                right: GlassTokens.margin,
                bottom:
                    safePadding.bottom +
                    (layout.toolbarDock == ToolbarDock.bottom ? 66 : 10),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.min(
                        constraints.maxWidth - GlassTokens.margin * 2,
                        wide ? 860 : 340,
                      ),
                    ),
                    child: DocumentTabBar(
                      sessions: _sessions,
                      activeIndex: _activeSessionIndex,
                      compact: !wide,
                      onSelect: (idx) => unawaited(_switchToTab(idx)),
                      onClose: (idx) => unawaited(_closeTab(idx)),
                      onCloseOthers: (idx) => unawaited(_closeOtherTabs(idx)),
                      onCloseAll: () => unawaited(_closeAllTabs()),
                      onReorder: _reorderTabs,
                      onNewTab: () => unawaited(open()),
                      onOpenInNewWindow: Platform.isWindows
                          ? (idx) {
                              final p = _sessions[idx].localPath;
                              if (p != null) {
                                unawaited(_spawnNativeWindowForPath(p));
                              }
                            }
                          : null,
                    ),
                  ),
                ),
              ),

            // Floating Mini File Explorer overlay.
            if (!inCleanReading && _explorerVisible) ...[
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => _update(() => _explorerVisible = false),
                ),
              ),
              Positioned(
                right: GlassTokens.margin,
                top:
                    safePadding.top +
                    (_toolbarOccupiesTopBand ? 70 + _barExtra : 14),
                width: math.min(
                  360,
                  constraints.maxWidth - GlassTokens.margin * 2,
                ),
                height: math.min(
                  520,
                  constraints.maxHeight -
                      safePadding.top -
                      safePadding.bottom -
                      100,
                ),
                child: MiniExplorerPanel(
                  compact: !wide,
                  initialPathOrTree: _explorerLastLocation,
                  history: _explorerHistory,
                  onHistoryChanged: (encoded) => unawaited(
                    database.setSetting('explorer_history_v2', encoded),
                  ),
                  initialSortOrder: _explorerSortOrder,
                  onSortOrderChanged: (next) {
                    _explorerSortOrder = next;
                    unawaited(
                      database.setSetting('explorer_sort', next.encode()),
                    );
                  },
                  onOpenInNewWindow: Platform.isWindows
                      ? (p) => unawaited(_spawnNativeWindowForPath(p))
                      : null,
                  onLocationChanged: (loc) {
                    _explorerLastLocation = loc;
                    unawaited(database.setSetting('explorer_last_path', loc));
                  },
                  onOpenPdf: _openFromExplorer,
                  onClose: () => _update(() => _explorerVisible = false),
                ),
              ),
            ],

            // Compact Markup Sub-Bar (attached cleanly near top/bottom when active).
            if (!inCleanReading && markupController.active && !searchVisible)
              Positioned(
                left: GlassTokens.margin,
                right: GlassTokens.margin,
                top: _toolbarOccupiesTopBand
                    ? safePadding.top + 62 + _barExtra
                    : safePadding.top + 10,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.max(
                        200,
                        constraints.maxWidth - GlassTokens.margin * 2,
                      ),
                    ),
                    child: MarkupToolBar(
                      controller: markupController,
                      busy: busy,
                      onExportPdf: () => unawaited(exportMarkupPdf()),
                      onExit: () => markupController.setActive(false),
                      onEmbed: _activeReadOnly || localPath == null
                          ? null
                          : () => unawaited(_embedDrawings()),
                    ),
                  ),
                ),
              ),

            // Independent floating Toolbar Bubble (when toolbar collapsed to bubble).
            if (toolbarBubbleVisible)
              Positioned(
                left: toolbarBubblePos.x,
                top: toolbarBubblePos.y,
                child: GestureDetector(
                  onPanUpdate: (details) => _dragToolbarBubble(
                    details.delta,
                    constraints.biggest,
                    bubbleSize,
                    safePadding,
                  ),
                  onPanEnd: (_) => _endToolbarBubbleDrag(
                    constraints.biggest,
                    bubbleSize,
                    safePadding,
                  ),
                  child: GlassBubble(
                    icon: Icons.tune_rounded,
                    tooltip: 'Expand reading toolbar · Drag to move',
                    size: bubbleSize,
                    active: markupController.active || hasPendingBookmarkEdits,
                    onTap: () {
                      toolbarVisibility.onToolbarInteraction();
                      unawaited(
                        _setLayout(
                          layout.copyWith(toolbarCollapsedToBubble: false),
                        ),
                      );
                    },
                  ),
                ),
              ),

            // Dedicated edge-aware reveal target when toolbar is hidden
            // (NOT shown in Android clean-reading mode).
            if (!inCleanReading && !toolbarVisibility.visible && !searchVisible)
              buildRevealTarget(),

            if (!inCleanReading && searchVisible && searcher.matches.isNotEmpty)
              Positioned(
                right: 0,
                top: safePadding.top + 70,
                bottom: safePadding.bottom + 70,
                width: 14,
                child: _searchTicks(context),
              ),

            // Floating Liquid Glass search pill overlay.
            if (!inCleanReading && searchVisible)
              Positioned(
                left: GlassTokens.margin,
                right: GlassTokens.margin,
                top: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: _searchOverlay(context),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _handleSystemBack(bool didPop, Object? result) async {
    if (didPop) return;
    if (widget.lock?.locked ?? false) {
      // The reader is behind the lock, so back leaves the app.
      await SystemNavigator.pop();
      return;
    }
    if (cleanReading.active) {
      await _exitCleanReading();
      return;
    }
    if (_explorerVisible) {
      _update(() => _explorerVisible = false);
      return;
    }
    if (searchVisible) {
      _setSearchVisible(false);
      return;
    }
    if (markupController.active) {
      markupController.setActive(false);
      return;
    }
    if (immersive) {
      await toggleImmersive();
      return;
    }
    if (panelVisible && hasDocument) {
      _collapseBookmarkPanelToBubble();
      return;
    }
    await _settleSaves();
    if (!mounted) return;
    if (!hasPendingBookmarkEdits) {
      // Everything is saved now, so this may close the app.
      await SystemNavigator.pop();
      return;
    }
    if (!await _resolveUnsavedChanges() || !mounted) return;
    if (hasPendingBookmarkEdits) {
      final previousPosition = currentDestination();
      _update(() {
        _pendingRestore = previousPosition;
        _openingViewer = true;
        _pendingDestinationEdits.clear();
        _clearPendingOutlineReorg();
        revision++;
        outline = [];
      });
      notice('Unsaved changes discarded.');
    }
  }

  /// Whether [key] turns pages instead of changing the volume.
  bool _isVolumeKey(LogicalKeyboardKey key) =>
      _volumeKeys &&
      hasDocument &&
      (key == LogicalKeyboardKey.audioVolumeDown ||
          key == LogicalKeyboardKey.audioVolumeUp);

  /// The viewer has keys of its own. Those of the user come first.
  bool? _onViewerKey(
    PdfViewerKeyHandlerParams params,
    LogicalKeyboardKey key,
    bool isRealKeyPress,
  ) {
    if (_isVolumeKey(key)) return false;
    final action = ReaderShortcuts.resolveKey(
      key,
      readerOpen: hasDocument,
      repeat: !isRealKeyPress,
    );
    if (action == null) return null;
    final sideways =
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight;
    if (sideways &&
        (action == ReaderShortcutAction.nextPage ||
            action == ReaderShortcutAction.previousPage) &&
        controller.layout.documentSize.width >
            controller.visibleRect.width + 4) {
      // The page is wider than the window, so the arrows move it.
      return null;
    }
    return _perform(action) == KeyEventResult.handled;
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (_isVolumeKey(event.logicalKey) &&
        !ReaderShortcuts.isTextInputFocused()) {
      if (event is! KeyUpEvent) {
        unawaited(
          _turnScreen(event.logicalKey == LogicalKeyboardKey.audioVolumeDown),
        );
      }
      return KeyEventResult.handled;
    }
    // Space presses the button that has the focus.
    if (event.logicalKey == LogicalKeyboardKey.space && !node.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    final action = ReaderShortcuts.resolve(event, readerOpen: hasDocument);
    return action == null ? KeyEventResult.ignored : _perform(action);
  }

  KeyEventResult _perform(ReaderShortcutAction action) {
    switch (action) {
      case ReaderShortcutAction.openFile:
        unawaited(open());
      case ReaderShortcutAction.save:
        if (hasPendingBookmarkEdits) unawaited(saveInPlace());
      case ReaderShortcutAction.saveCopy:
        if (hasPendingBookmarkEdits) {
          unawaited(Platform.isWindows ? saveWindowsAs() : saveCopy());
        }
      case ReaderShortcutAction.toggleBookmarkCurrentPage:
        unawaited(_toggleBookmarkCurrentPage());
      case ReaderShortcutAction.toggleBookmarkPanel:
        unawaited(togglePanel());
      case ReaderShortcutAction.openSearch:
        _setSearchVisible(true);
      case ReaderShortcutAction.toggleMarkup:
        markupController.toggleActive();
      case ReaderShortcutAction.zoomIn:
        unawaited(_zoom(true));
      case ReaderShortcutAction.zoomOut:
        unawaited(_zoom(false));
      case ReaderShortcutAction.resetZoom:
        unawaited(_resetZoom());
      case ReaderShortcutAction.previousPage:
        unawaited(_turnPage(false));
      case ReaderShortcutAction.nextPage:
        unawaited(_turnPage(true));
      case ReaderShortcutAction.firstPage:
        if (count > 0) unawaited(goTo(1));
      case ReaderShortcutAction.lastPage:
        if (count > 0) unawaited(goTo(count));
      case ReaderShortcutAction.escape:
        _onEscape();
      case ReaderShortcutAction.rotateClockwise:
        unawaited(rotateClockwise());
      case ReaderShortcutAction.rotateCounterclockwise:
        unawaited(rotateCounterclockwise());
      case ReaderShortcutAction.toggleFullScreen:
        unawaited(toggleImmersive());
      case ReaderShortcutAction.undoMarkup:
        if (markupController.active && markupController.canUndo) {
          markupController.undo();
        } else if (_bookmarkUndoStack.isNotEmpty) {
          _undoBookmarkMove();
          if (!panelVisible) notice('Bookmark change undone.');
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.redoMarkup:
        if (markupController.active && markupController.canRedo) {
          markupController.redo();
        } else if (_bookmarkRedoStack.isNotEmpty) {
          _redoBookmarkMove();
          if (!panelVisible) notice('Bookmark change redone.');
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.deleteSelectedMarkup:
        if (markupController.active && markupController.selectedId != null) {
          markupController.deleteSelected();
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.cutBookmark:
        if (panelVisible && _selectedBookmarkIds.isNotEmpty) {
          _cutSelectedBookmarks();
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.pasteBookmark:
        if (panelVisible && _cutBookmarkIds.isNotEmpty) {
          unawaited(_pasteCutBookmarks());
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.historyBack:
        if (history.canGoBack) {
          unawaited(navigateBack());
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.historyForward:
        if (history.canGoForward) {
          unawaited(navigateForward());
        } else {
          return KeyEventResult.ignored;
        }
      case ReaderShortcutAction.openSettings:
        unawaited(showSettings());
      case ReaderShortcutAction.allTools:
        unawaited(_showAllTools());
      case ReaderShortcutAction.backup:
        unawaited(_showBackup());
      case ReaderShortcutAction.reportProblem:
        unawaited(_showReport());
      case ReaderShortcutAction.toolbarButtons:
        unawaited(showToolbarButtons(context));
      case ReaderShortcutAction.openShortcuts:
        unawaited(_showShortcuts());
      case ReaderShortcutAction.toggleExplorer:
        _update(() => _explorerVisible = !_explorerVisible);
      case ReaderShortcutAction.print:
        unawaited(_print());
      case ReaderShortcutAction.closeTab:
        if (_activeSessionIndex < 0) return KeyEventResult.ignored;
        unawaited(_closeTab(_activeSessionIndex));
      case ReaderShortcutAction.nextTab || ReaderShortcutAction.previousTab:
        final tabs = _sessions.length;
        if (tabs < 2) return KeyEventResult.ignored;
        final by = action == ReaderShortcutAction.nextTab ? 1 : -1;
        unawaited(_switchToTab((_activeSessionIndex + by) % tabs));
      case ReaderShortcutAction.nextScreen:
        unawaited(_turnScreen(true));
      case ReaderShortcutAction.previousScreen:
        unawaited(_turnScreen(false));
      case ReaderShortcutAction.goToPage:
        unawaited(jumpToPage());
      case ReaderShortcutAction.showThumbnails:
        unawaited(_showThumbnails());
      case ReaderShortcutAction.nextMatch:
        unawaited(searchStep(true));
      case ReaderShortcutAction.previousMatch:
        unawaited(searchStep(false));
      case ReaderShortcutAction.toggleSinglePage:
        unawaited(togglePaging());
      case ReaderShortcutAction.toggleTwoPages:
        unawaited(_toggleTwoPages());
      case ReaderShortcutAction.fitPage:
        unawaited(setViewMode(ReaderViewMode.fitPage));
      case ReaderShortcutAction.cropMargins:
        unawaited(_toggleCrop());
      case ReaderShortcutAction.toggleAutoScroll:
        unawaited(_toggleAutoScroll());
      case ReaderShortcutAction.openFilters:
        unawaited(_showReadingFiltersDialog());
      case ReaderShortcutAction.nextReadingMode:
        _nextMode();
      case ReaderShortcutAction.lowestLight:
        unawaited(ScreenLight.instance.toggleLowest());
      case ReaderShortcutAction.focusReading:
        unawaited(_showFocusReader());
      case ReaderShortcutAction.skimPages:
        unawaited(_skim());
      case ReaderShortcutAction.columnMode:
        unawaited(_toggleColumns());
      case ReaderShortcutAction.nextPicture:
        unawaited(_toPicture(true));
      case ReaderShortcutAction.previousPicture:
        unawaited(_toPicture(false));
      case ReaderShortcutAction.nextFile:
        unawaited(_openNextFile());
      case ReaderShortcutAction.sideways:
        unawaited(_toggleSideways());
      case ReaderShortcutAction.lockTouch:
        ComfortLayer.locked.value = true;
      case ReaderShortcutAction.oneHanded:
        ComfortLayer.oneHanded.value = !ComfortLayer.oneHanded.value;
      case ReaderShortcutAction.nextProfile:
        _nextProfile();
      case ReaderShortcutAction.profiles:
        unawaited(_showProfiles());
      case ReaderShortcutAction.backgroundSound:
        _toggleSound();
      case ReaderShortcutAction.lookSettings:
        unawaited(_showLook());
      case ReaderShortcutAction.scrollbar:
        final next = ScrollbarShown.fromName(Look.scrollbar.value).next;
        Look.scrollbar.value = next.name;
        notice('Scrollbar: ${tr(next.label)}');
      case ReaderShortcutAction.toolbarSet:
        _toggleToolbarSet();
      case ReaderShortcutAction.screenBrighter:
        unawaited(ScreenLight.instance.change(ScreenLight.step));
      case ReaderShortcutAction.screenDarker:
        unawaited(ScreenLight.instance.change(-ScreenLight.step));
      case ReaderShortcutAction.highlight:
        unawaited(_markSelection(MarkKind.highlight));
      case ReaderShortcutAction.underline:
        unawaited(_markSelection(MarkKind.underline));
      case ReaderShortcutAction.addNote:
        unawaited(_addNote());
      case ReaderShortcutAction.showMarks:
        unawaited(_showMarks());
      case ReaderShortcutAction.searchLibrary:
        unawaited(_searchLibrary());
      case ReaderShortcutAction.lockApp:
        _lockApp();
      case ReaderShortcutAction.password:
        unawaited(_changePassword());
      case ReaderShortcutAction.mergePdfs:
        unawaited(_mergePdfs());
      case ReaderShortcutAction.splitPdf:
        unawaited(_splitPdf());
      case ReaderShortcutAction.shrinkPdf:
        unawaited(_shrinkPdf());
      case ReaderShortcutAction.organizePages:
        unawaited(_organizePages());
      case ReaderShortcutAction.readAloud:
        _toggleReadAloud();
      case ReaderShortcutAction.textView:
        unawaited(_showTextView());
      case ReaderShortcutAction.lockView:
        _toggleViewLock();
      case ReaderShortcutAction.timeLeft:
        _toggleTimeLeft();
      case ReaderShortcutAction.bookmarkHeadings:
        unawaited(_bookmarkHeadings());
      case ReaderShortcutAction.checkBookmarks:
        unawaited(_checkBookmarks());
      case ReaderShortcutAction.tidyPdf:
        unawaited(_tidyPdf());
      case ReaderShortcutAction.bookmarkContents:
        unawaited(_bookmarkContents());
      case ReaderShortcutAction.importBookmarks:
        unawaited(_importBookmarks());
      case ReaderShortcutAction.exportBookmarks:
        unawaited(_exportBookmarks());
      case ReaderShortcutAction.highlightColor:
        unawaited(_chooseHighlightColor());
      case ReaderShortcutAction.embedDrawings:
        unawaited(_embedDrawings());
      case ReaderShortcutAction.eraser:
        if (!hasDocument) return KeyEventResult.ignored;
        markupController
          ..setActive(true)
          ..setTool(MarkupTool.eraser);
      case ReaderShortcutAction.exportMarks:
        unawaited(_exportMarks());
      case ReaderShortcutAction.fillForm:
        unawaited(_fillForm());
      case ReaderShortcutAction.pen:
        _takePen();
      case ReaderShortcutAction.toggleToolbar:
        if (!hasDocument) return KeyEventResult.ignored;
        if (layout.toolbarCollapsedToBubble) {
          unawaited(
            _setLayout(layout.copyWith(toolbarCollapsedToBubble: false)),
          );
          toolbarVisibility.reveal();
        } else {
          toolbarVisibility.toggleManualVisibility();
        }
    }
    return KeyEventResult.handled;
  }

  PreferredSizeWidget _libraryAppBar(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AppBar(
      title: const ReadoraWordmark(
        iconSize: 28,
        fontSize: 18,
        showSubtitle: true,
      ),
      actions: [
        GlassIconButton(
          tooltip: 'Mini Explorer (browse folders)',
          selected: _explorerVisible,
          onPressed: () => _update(() => _explorerVisible = !_explorerVisible),
          icon: Icons.folder_outlined,
        ),
        GlassIconButton(
          tooltip: 'Notifications',
          onPressed: () =>
              unawaited(showNotificationHistoryDialog(context, _notifications)),
          icon: Icons.notifications_outlined,
        ),
        GlassIconButton(
          tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
          onPressed: () => unawaited(_toggleLightDarkTheme()),
          icon: isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        ),
        GlassIconButton(
          tooltip: 'Settings',
          onPressed: showSettings,
          icon: Icons.tune,
        ),
        GlassIconButton(
          tooltip: 'Open a file',
          onPressed: open,
          icon: Icons.folder_open_outlined,
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  /// The library is warm at night when that is chosen.
  Widget _libraryBody(BuildContext context) =>
      Look.warmStart.value && Look.isNight(DateTime.now())
      ? ReadingFilter(
          settings: const ReadingFilterSettings(warmth: .6, lessBlue: .5),
          child: _libraryList(context),
        )
      : _libraryList(context);

  Widget _libraryList(BuildContext context) => SafeArea(
    child: Stack(
      children: [
        libraryLoading
            ? const Center(child: CircularProgressIndicator())
            : LibraryPanel(
                documents: libraryRows,
                onOpen: openFromLibrary,
                onTogglePin: togglePin,
                onRemove: removeFromLibrary,
                onRelink: relinkFromLibrary,
                onRemoveAll: _removeAll,
                onPinAll: _pinAll,
                onOpenPicker: open,
                onSearchInside: () => unawaited(_searchLibrary()),
                covers: _covers,
              ),
        if (_explorerVisible) ...[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => _update(() => _explorerVisible = false),
            ),
          ),
          Positioned(
            right: 12,
            top: 8,
            bottom: 12,
            width: math.min(360, MediaQuery.sizeOf(context).width - 24),
            child: MiniExplorerPanel(
              compact: !WorkspaceBreakpoints.isWide(
                MediaQuery.sizeOf(context).width,
              ),
              initialPathOrTree: _explorerLastLocation,
              history: _explorerHistory,
              onHistoryChanged: (encoded) => unawaited(
                database.setSetting('explorer_history_v2', encoded),
              ),
              initialSortOrder: _explorerSortOrder,
              onSortOrderChanged: (next) {
                _explorerSortOrder = next;
                unawaited(database.setSetting('explorer_sort', next.encode()));
              },
              onOpenInNewWindow: Platform.isWindows
                  ? (p) => unawaited(_spawnNativeWindowForPath(p))
                  : null,
              onLocationChanged: (loc) {
                _explorerLastLocation = loc;
                unawaited(database.setSetting('explorer_last_path', loc));
              },
              onOpenPdf: _openFromExplorer,
              onClose: () => _update(() => _explorerVisible = false),
            ),
          ),
        ],
      ],
    ),
  );
}
