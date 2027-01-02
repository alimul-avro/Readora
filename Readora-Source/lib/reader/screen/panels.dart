part of '../../main.dart';

/// Where toolbar, bookmark panel and bubbles are.
extension _ScreenPanels on _ReaderScreenState {
  void _collapseBookmarkPanelToBubble() {
    if (!panelVisible) return;
    bookmarkAutoHide.onPanelClosed();
    unawaited(_setLayout(layout.copyWith(dock: PanelDock.hidden)));
  }

  void _openBookmarkPanelFromBubble() {
    if (panelVisible) return;
    unawaited(
      _setLayout(layout.copyWith(dock: PanelDock.floating, collapsed: false)),
    );
    bookmarkAutoHide.onPanelOpened();
  }

  Future<void> _handleAndroidCanvasTap() async {
    if (!Platform.isAndroid || !hasDocument || markupController.active) return;

    if (!cleanReading.active) {
      final snapshot = CleanReadingSnapshot(
        toolbarVisible: toolbarVisibility.visible,
        toolbarCollapsedToBubble: layout.toolbarCollapsedToBubble,
        bookmarkPanelOpen: panelVisible,
        searchVisible: searchVisible,
        markupActive: markupController.active,
        wasImmersive: immersive,
      );
      cleanReading.enter(snapshot);
      toolbarVisibility.setPinnedOpen(false);
      bookmarkAutoHide.setPaused(true);
      await ImmersiveMode.enter();
      return;
    }

    await _exitCleanReading();
  }

  Future<void> _exitCleanReading() async {
    final restored = cleanReading.exit();
    if (restored == null) return;
    bookmarkAutoHide.setPaused(false);
    if (!restored.wasImmersive) {
      await ImmersiveMode.exit();
    }
    if (!mounted) return;
    // Restore exact prior UI configuration without altering saved preferences.
    if (restored.toolbarVisible) {
      toolbarVisibility.reveal();
    } else {
      toolbarVisibility.hide();
    }
    _update(() {
      searchVisible = restored.searchVisible;
    });
    if (restored.bookmarkPanelOpen) {
      bookmarkAutoHide.onPanelOpened();
    }
  }

  Future<void> toggleImmersive() async {
    if (!hasDocument) return;
    final next = !immersive;
    if (next) {
      _layoutBeforeImmersive = layout;
    }
    _update(() => immersive = next);
    if (next) {
      await ImmersiveMode.enter();
      return;
    }
    await ImmersiveMode.exit();
    final restore = _layoutBeforeImmersive;
    _layoutBeforeImmersive = null;
    if (restore != null && restore.encode() != layout.encode()) {
      await _setLayout(restore);
    }
  }

  void _setSearchVisible(bool visible) {
    _update(() {
      searchVisible = visible;
      if (!visible) _resultsShown = false;
    });
    toolbarVisibility.setPinnedOpen(visible || markupController.active);
  }

  void _onEscape() {
    if (hasDocument && _openingViewer && !_restoringTabs && !busy) {
      unawaited(closeDocument());
      return;
    }
    if (cleanReading.active) {
      unawaited(_exitCleanReading());
      return;
    }
    if (_explorerVisible) {
      _update(() => _explorerVisible = false);
      return;
    }
    if (_chosenMark != null) {
      unawaited(_chooseMark(null));
      return;
    }
    if (searchVisible) {
      _setSearchVisible(false);
      return;
    }
    if (markupController.active) {
      if (markupController.selectedId != null) {
        markupController.clearSelection();
      } else {
        markupController.setActive(false);
      }
      return;
    }
    if (immersive) {
      unawaited(toggleImmersive());
      return;
    }
    if (panelVisible) {
      _collapseBookmarkPanelToBubble();
    }
  }

  Future<void> togglePanel() async {
    if (!hasDocument) return;
    if (panelVisible) {
      _collapseBookmarkPanelToBubble();
    } else {
      _openBookmarkPanelFromBubble();
    }
  }

  Future<void> _persistLayout() async {
    try {
      await database.setPanelPreference('outline', layout.encode());
    } catch (_) {
      // Workspace persistence is best effort.
    }
  }

  void _dragPanel(
    Offset delta,
    Size viewport,
    double width,
    double height,
    EdgeInsets safePadding,
  ) {
    const margin = GlassTokens.margin;
    final minLeft = margin;
    final maxLeft = math.max(minLeft, viewport.width - width - margin);
    final minTop = safePadding.top + margin;
    final maxTop = math.max(
      minTop,
      viewport.height - safePadding.bottom - height - margin,
    );
    _update(() {
      layout = layout.copyWith(
        dock: PanelDock.floating,
        floatingX: (layout.floatingX + delta.dx).clamp(minLeft, maxLeft),
        floatingY: (layout.floatingY + delta.dy).clamp(minTop, maxTop),
      );
    });
  }

  void _dragBookmarkBubble(
    Offset delta,
    Size viewport,
    double bubbleSize,
    EdgeInsets safePadding,
  ) {
    final current = FloatingGeometry.clampBubble(
      x: layout.bookmarkBubbleX,
      y: layout.bookmarkBubbleY,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    final next = FloatingGeometry.clampBubble(
      x: current.x + delta.dx,
      y: current.y + delta.dy,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    _update(() {
      layout = layout.copyWith(
        bookmarkBubbleX: next.x,
        bookmarkBubbleY: next.y,
      );
    });
  }

  void _endBookmarkBubbleDrag(
    Size viewport,
    double bubbleSize,
    EdgeInsets safePadding,
  ) {
    final snapped = FloatingGeometry.snapBubbleToEdge(
      x: layout.bookmarkBubbleX,
      y: layout.bookmarkBubbleY,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    unawaited(
      _setLayout(
        layout.copyWith(bookmarkBubbleX: snapped.x, bookmarkBubbleY: snapped.y),
      ),
    );
  }

  void _dragToolbarBubble(
    Offset delta,
    Size viewport,
    double bubbleSize,
    EdgeInsets safePadding,
  ) {
    final current = FloatingGeometry.clampBubble(
      x: layout.toolbarBubbleX,
      y: layout.toolbarBubbleY,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    final next = FloatingGeometry.clampBubble(
      x: current.x + delta.dx,
      y: current.y + delta.dy,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    _update(() {
      layout = layout.copyWith(toolbarBubbleX: next.x, toolbarBubbleY: next.y);
    });
  }

  void _endToolbarBubbleDrag(
    Size viewport,
    double bubbleSize,
    EdgeInsets safePadding,
  ) {
    final snapped = FloatingGeometry.snapBubbleToEdge(
      x: layout.toolbarBubbleX,
      y: layout.toolbarBubbleY,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      bubbleSize: bubbleSize,
      safeTop: safePadding.top,
      safeBottom: safePadding.bottom,
    );
    unawaited(
      _setLayout(
        layout.copyWith(toolbarBubbleX: snapped.x, toolbarBubbleY: snapped.y),
      ),
    );
  }

  void _startToolbarDrag(Size viewport, EdgeInsets safePadding) {
    toolbarVisibility.onToolbarInteraction();
    _draggingToolbarFromDock = layout.toolbarDock != ToolbarDock.floating;
    if (_draggingToolbarFromDock) {
      // Seed floating origin from the toolbar's current docked side so dragging
      // never jumps abruptly.
      final seedX = switch (layout.toolbarDock) {
        ToolbarDock.left => GlassTokens.margin,
        ToolbarDock.right => math.max(GlassTokens.margin, viewport.width - 76),
        _ => math.max(GlassTokens.margin, viewport.width * 0.15),
      };
      final seedY = switch (layout.toolbarDock) {
        ToolbarDock.bottom => math.max(
          safePadding.top + GlassTokens.margin,
          viewport.height - safePadding.bottom - 72,
        ),
        ToolbarDock.left || ToolbarDock.right => math.max(
          safePadding.top + GlassTokens.margin,
          viewport.height * 0.16,
        ),
        _ => safePadding.top + 10,
      };
      _update(() {
        layout = layout.copyWith(
          toolbarDock: ToolbarDock.floating,
          toolbarFloatingX: seedX,
          toolbarFloatingY: seedY,
        );
      });
    }
  }

  void _dragToolbar(Offset delta, Size viewport, EdgeInsets safePadding) {
    const margin = GlassTokens.margin;
    final maxX = math.max(margin, viewport.width - 140);
    final minY = safePadding.top + margin;
    final maxY = math.max(minY, viewport.height - safePadding.bottom - 64);
    _update(() {
      layout = layout.copyWith(
        toolbarDock: ToolbarDock.floating,
        toolbarFloatingX: (layout.toolbarFloatingX + delta.dx).clamp(
          margin,
          maxX,
        ),
        toolbarFloatingY: (layout.toolbarFloatingY + delta.dy).clamp(
          minY,
          maxY,
        ),
      );
    });
  }

  void _endToolbarDrag(Size viewport, EdgeInsets safePadding) {
    // Gently snap to the nearest viewport edge if released near one, while
    // allowing free floating when released in the interior.
    final snapped = FloatingGeometry.detectNearestEdge(
      centerX: layout.toolbarFloatingX + 80,
      centerY: layout.toolbarFloatingY + 24,
      viewportWidth: viewport.width,
      viewportHeight: viewport.height,
      threshold: 54,
    );
    if (snapped != null && _draggingToolbarFromDock) {
      unawaited(_setLayout(layout.copyWith(toolbarDock: snapped)));
    } else if (snapped != null &&
        (layout.toolbarFloatingY <= safePadding.top + 28 ||
            layout.toolbarFloatingY >=
                viewport.height - safePadding.bottom - 88 ||
            layout.toolbarFloatingX <= 28 ||
            layout.toolbarFloatingX >= viewport.width - 170)) {
      unawaited(_setLayout(layout.copyWith(toolbarDock: snapped)));
    } else {
      unawaited(_persistLayout());
    }
    _draggingToolbarFromDock = false;
  }

  void _resizePanelEdge(
    PanelResizeEdge edge,
    Offset delta,
    Size viewport,
    EdgeInsets safePadding,
    _PanelBox currentBox,
  ) {
    const margin = GlassTokens.margin;
    if (layout.dock != PanelDock.floating) {
      final sign = layout.dock == PanelDock.right ? -1.0 : 1.0;
      _update(() {
        layout = layout.copyWith(width: layout.width + delta.dx * sign);
      });
      return;
    }

    final minLeft = margin;
    final maxRight = viewport.width - margin;
    final minTop = safePadding.top + margin;
    final maxBottom = viewport.height - safePadding.bottom - margin;

    const minW = WorkspaceBreakpoints.minFloatingWidth;
    final maxW = math.max(
      minW,
      math.min(WorkspaceBreakpoints.maxFloatingWidth, maxRight - minLeft),
    );
    const minH = WorkspaceBreakpoints.minFloatingHeight;
    final maxH = math.max(minH, maxBottom - minTop);

    var left = currentBox.left;
    var top = currentBox.top;
    var right = currentBox.left + currentBox.width;
    var bottom = currentBox.top + currentBox.height;

    final resizesLeft =
        edge == PanelResizeEdge.left ||
        edge == PanelResizeEdge.topLeft ||
        edge == PanelResizeEdge.bottomLeft;
    final resizesRight =
        edge == PanelResizeEdge.right ||
        edge == PanelResizeEdge.topRight ||
        edge == PanelResizeEdge.bottomRight;
    final resizesTop =
        edge == PanelResizeEdge.top ||
        edge == PanelResizeEdge.topLeft ||
        edge == PanelResizeEdge.topRight;
    final resizesBottom =
        edge == PanelResizeEdge.bottom ||
        edge == PanelResizeEdge.bottomLeft ||
        edge == PanelResizeEdge.bottomRight;

    if (resizesLeft) {
      left = (left + delta.dx).clamp(
        math.max(minLeft, right - maxW),
        right - minW,
      );
    }
    if (resizesRight) {
      right = (right + delta.dx).clamp(
        left + minW,
        math.min(maxRight, left + maxW),
      );
    }
    if (resizesTop) {
      top = (top + delta.dy).clamp(
        math.max(minTop, bottom - maxH),
        bottom - minH,
      );
    }
    if (resizesBottom) {
      bottom = (bottom + delta.dy).clamp(
        top + minH,
        math.min(maxBottom, top + maxH),
      );
    }

    _update(() {
      layout = layout.copyWith(
        dock: PanelDock.floating,
        floatingX: left,
        floatingY: top,
        floatingWidth: right - left,
        floatingHeight: bottom - top,
      );
    });
  }

  bool get _toolbarOccupiesTopBand =>
      !cleanReading.active &&
      toolbarVisibility.visible &&
      !layout.toolbarCollapsedToBubble &&
      (layout.toolbarDock == ToolbarDock.top ||
          (layout.toolbarDock == ToolbarDock.floating &&
              layout.toolbarFloatingY < 96));

  /// Whether the bookmarks have a place of their own next to the page.
  bool _panelBeside(BoxConstraints c, bool wide) =>
      _prefs.panelBeside && wide && !layout.collapsed && c.maxWidth >= 840;

  _PanelBox? _panelBox(BoxConstraints c, bool wide, EdgeInsets safePadding) {
    const margin = GlassTokens.margin;
    final topToolbarClearance = _toolbarOccupiesTopBand
        ? 64.0 + _barExtra
        : 0.0;
    final topFloor = safePadding.top + margin + topToolbarClearance;
    final bottomCeiling = c.maxHeight - safePadding.bottom - margin;
    final availHeight = math.max(
      WorkspaceBreakpoints.minFloatingHeight,
      bottomCeiling - topFloor,
    );

    if (!wide) {
      final maxW = math.max(
        WorkspaceBreakpoints.minFloatingWidth,
        c.maxWidth - margin * 2,
      );
      final width = layout.floatingWidth.clamp(
        WorkspaceBreakpoints.minFloatingWidth,
        maxW,
      );
      final maxH = math.max(
        WorkspaceBreakpoints.minFloatingHeight,
        math.min(availHeight, c.maxHeight * 0.78),
      );
      final height = layout.floatingHeight.clamp(
        WorkspaceBreakpoints.minFloatingHeight,
        maxH,
      );
      if (_panelBeside(c, wide)) {
        // A hinge in the middle divides the screen by itself.
        final hinge = MediaQuery.displayFeaturesOf(context)
            .where(
              (feature) =>
                  feature.bounds.height >= c.maxHeight * .9 &&
                  feature.bounds.left > WorkspaceBreakpoints.minFloatingWidth &&
                  feature.bounds.right < c.maxWidth - 300,
            )
            .firstOrNull;
        return _PanelBox(
          left: margin,
          top: topFloor,
          width: hinge == null
              ? math.min(width.toDouble(), c.maxWidth * .45)
              : hinge.bounds.left - margin * 2,
          height: availHeight,
        );
      }

      final left = layout.floatingX
          .clamp(margin, math.max(margin, c.maxWidth - width - margin))
          .toDouble();
      final top = layout.floatingY
          .clamp(topFloor, math.max(topFloor, bottomCeiling - height))
          .toDouble();
      return _PanelBox(left: left, top: top, width: width, height: height);
    }

    if (layout.collapsed) {
      final height = math.min(300.0, availHeight);
      return _PanelBox(
        left: layout.dock == PanelDock.right
            ? c.maxWidth - 56 - margin
            : margin,
        top: topFloor,
        width: 56,
        height: math.max(160.0, height),
      );
    }

    final maxW = math.max(
      WorkspaceBreakpoints.minFloatingWidth,
      math.min(WorkspaceBreakpoints.maxFloatingWidth, c.maxWidth - margin * 2),
    );
    final width = layout.floatingWidth.clamp(
      WorkspaceBreakpoints.minFloatingWidth,
      maxW,
    );
    final height = layout.floatingHeight.clamp(
      WorkspaceBreakpoints.minFloatingHeight,
      availHeight,
    );

    final left = layout.floatingX
        .clamp(margin, math.max(margin, c.maxWidth - width - margin))
        .toDouble();
    final top = layout.floatingY
        .clamp(topFloor, math.max(topFloor, bottomCeiling - height))
        .toDouble();
    return _PanelBox(left: left, top: top, width: width, height: height);
  }
}
