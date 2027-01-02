import 'package:flutter/foundation.dart' show ValueListenable;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide Text;

import '../core/look.dart';
import '../core/preferences.dart';
import '../markup/markup_controller.dart';
import '../markup/markup_models.dart';
import '../ui/liquid_glass.dart';
import '../workspace/workspace_layout.dart';
import 'reader_shortcuts.dart';
import 'screen_light_controls.dart';
import 'view_mode.dart';
import '../ui/language.dart';

/// One more entry of the "More" menu.
class ReaderMenuAction {
  const ReaderMenuAction(
    this.label,
    this.onSelected, {
    this.checked,
    this.shortcut,
  });

  /// A heading above the actions that follow.
  const ReaderMenuAction.heading(this.label)
    : onSelected = null,
      checked = null,
      shortcut = null;

  final String label;

  /// Null for a heading.
  final VoidCallback? onSelected;

  final ReaderShortcutAction? shortcut;

  /// Null when it isn't a switch.
  final bool? checked;
}

/// The buttons that can be taken off the toolbar.
const toolbarButtons = {
  'history': 'Back and forward',
  'pages': 'Pages',
  'zoom': 'Zoom',
  'fit': 'Fit width and page',
  'rotate': 'Rotate',
  'bookmark': 'Add bookmark',
  'bookmarks': 'Bookmarks',
  'search': 'Search',
  'markup': 'Markup tools',
  'explorer': 'Mini Explorer',
  'screenLight': 'Brightness of the screen',
  'filters': 'Brightness and filters',
  'theme': 'Light and dark',
  'fullScreen': 'Full screen',
  'bubble': 'Collapse to a bubble',
  'settings': 'Settings',
  'close': 'Close document',
};

/// Single unified, movable, 4-edge dockable, floating, and bubble-collapsible
/// Apple Liquid Glass reading toolbar for Windows and Android.
class UnifiedReadingToolbar extends StatelessWidget {
  const UnifiedReadingToolbar({
    super.key,
    required this.wide,
    required this.dock,
    required this.documentName,
    required this.page,
    required this.pageCount,
    required this.zoomPercent,
    required this.canGoBack,
    required this.canGoForward,
    required this.hasStagedBookmarkEdits,
    required this.currentPageBookmarked,
    required this.panelVisible,
    required this.searchVisible,
    required this.markupActive,
    required this.hasMarkupShapes,
    required this.immersive,
    required this.busy,
    required this.viewMode,
    required this.singlePage,
    required this.rotationQuarterTurns,
    required this.glassMode,
    required this.isDarkTheme,
    required this.toolbarAutoHideEnabled,
    required this.bookmarkAutoHideEnabled,
    required this.onBack,
    required this.onForward,
    required this.onPreviousPage,
    required this.onNextPage,
    required this.onJumpToPage,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onResetZoom,
    required this.onSetViewMode,
    required this.onToggleSinglePage,
    required this.onRotateCw,
    required this.onRotateCcw,
    required this.onResetRotation,
    required this.onToggleBookmarkCurrentPage,
    required this.onToggleBookmarkPanel,
    required this.onToggleSearch,
    required this.onToggleMarkup,
    required this.onExportMarkupPdf,
    required this.onSaveAction,
    required this.onToggleImmersive,
    required this.onToggleTheme,
    required this.onToggleGlass,
    required this.onOpenToolbarAutoHideSettings,
    required this.onOpenBookmarkAutoHideSettings,
    required this.onSetToolbarDock,
    required this.onCollapseToBubble,
    required this.onHideToolbar,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    this.explorerVisible = false,
    this.filterActive = false,
    this.readOnly = false,
    this.tools = const [],
    this.hidden = const {},
    this.onAllTools,
    this.onToggleExplorer,
    this.onOpenReadingFilters,
    this.onNextMode,
    this.onShowDocumentInfo,
    this.onOpenNotificationHistory,
    this.onOpenSettings,
    this.onMenuOpened,
    this.onMenuClosed,
    this.onScrollInteraction,
    required this.onShowAbout,
    required this.onCloseDocument,
  });

  final bool wide;
  final ToolbarDock dock;
  final String documentName;
  final int page;
  final int pageCount;
  final ValueListenable<int> zoomPercent;
  final bool canGoBack;
  final bool canGoForward;
  final bool hasStagedBookmarkEdits;
  final bool currentPageBookmarked;
  final bool panelVisible;
  final bool searchVisible;
  final bool markupActive;
  final bool hasMarkupShapes;
  final bool immersive;
  final bool busy;
  final ReaderViewMode viewMode;
  final bool singlePage;
  final int rotationQuarterTurns;
  final GlassMode glassMode;
  final bool isDarkTheme;
  final bool toolbarAutoHideEnabled;
  final bool bookmarkAutoHideEnabled;

  final VoidCallback onBack;
  final VoidCallback onForward;
  final VoidCallback onPreviousPage;
  final VoidCallback onNextPage;
  final VoidCallback onJumpToPage;
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;
  final VoidCallback onResetZoom;
  final void Function(ReaderViewMode mode) onSetViewMode;
  final VoidCallback onToggleSinglePage;
  final VoidCallback onRotateCw;
  final VoidCallback onRotateCcw;
  final VoidCallback onResetRotation;
  final VoidCallback onToggleBookmarkCurrentPage;
  final VoidCallback onToggleBookmarkPanel;
  final VoidCallback onToggleSearch;
  final VoidCallback onToggleMarkup;
  final VoidCallback onExportMarkupPdf;
  final void Function(String action) onSaveAction;
  final VoidCallback onToggleImmersive;
  final VoidCallback onToggleTheme;
  final VoidCallback onToggleGlass;
  final VoidCallback onOpenToolbarAutoHideSettings;
  final VoidCallback onOpenBookmarkAutoHideSettings;
  final void Function(ToolbarDock dock) onSetToolbarDock;
  final VoidCallback onCollapseToBubble;
  final VoidCallback onHideToolbar;
  final VoidCallback onDragStart;
  final void Function(Offset delta) onDragUpdate;
  final VoidCallback onDragEnd;
  final bool explorerVisible;
  final bool filterActive;
  final bool readOnly;
  final List<ReaderMenuAction> tools;

  /// Names of [toolbarButtons] that are off.
  final Set<String> hidden;

  /// Shows everything. The menu then has only [tools] and what belongs to the page.
  final VoidCallback? onAllTools;
  final VoidCallback? onToggleExplorer;
  final VoidCallback? onOpenReadingFilters;
  final VoidCallback? onNextMode;
  final VoidCallback? onShowDocumentInfo;
  final VoidCallback? onOpenNotificationHistory;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onMenuOpened;
  final VoidCallback? onMenuClosed;
  final VoidCallback? onScrollInteraction;
  final VoidCallback onShowAbout;
  final VoidCallback onCloseDocument;

  bool get _showShortcutHints => !Platform.isAndroid;

  String _toolLabel(ReaderMenuAction tool) => switch (tool.shortcut) {
    final shortcut? => _tip(tool.label, shortcut),
    null => tool.label,
  };

  String _tip(String label, ReaderShortcutAction action) =>
      ReaderShortcuts.tooltip(label, action, showShortcut: _showShortcutHints);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final vertical = dock.isVertical;
    final scale = Look.buttonScale.value.clamp(.7, 1.6);
    final btnSize =
        scale *
        (Platform.isAndroid
            ? GlassTokens.touchControlSize
            : wide
            ? GlassTokens.controlSize
            : GlassTokens.compactControlSize);
    bool shows(String name) => !hidden.contains(name);
    final iconSize = (wide ? 18.5 : 18.0) * scale;

    final dragHandle = Tooltip(
      message: tr('Drag toolbar to move or dock to any edge'),
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => onDragStart(),
          onPanUpdate: (details) => onDragUpdate(details.delta),
          onPanEnd: (_) => onDragEnd(),
          child: Padding(
            padding: vertical
                ? const EdgeInsets.symmetric(horizontal: 8, vertical: 6)
                : const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
            child: Icon(
              vertical ? Icons.drag_handle_rounded : Icons.drag_indicator,
              size: 17,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );

    final sep = GlassSeparator(vertical: !vertical);

    final parts = <String, List<Widget>>{
      'history': [
        GlassIconButton(
          icon: Icons.arrow_back_rounded,
          tooltip: _tip(
            'Back in reading history',
            ReaderShortcutAction.historyBack,
          ),
          size: btnSize,
          iconSize: iconSize,
          onPressed: canGoBack ? onBack : null,
        ),
        GlassIconButton(
          icon: Icons.arrow_forward_rounded,
          tooltip: _tip(
            'Forward in reading history',
            ReaderShortcutAction.historyForward,
          ),
          size: btnSize,
          iconSize: iconSize,
          onPressed: canGoForward ? onForward : null,
        ),
      ],
      'pages': [
        GlassIconButton(
          icon: vertical ? Icons.keyboard_arrow_up : Icons.chevron_left,
          tooltip: _tip('Previous page', ReaderShortcutAction.previousPage),
          size: btnSize,
          iconSize: iconSize,
          onPressed: page > 1 ? onPreviousPage : null,
        ),
        GlassPageChip(
          label: vertical ? '$page' : '$page / $pageCount',
          tooltip: 'Page $page of $pageCount · Tap to jump',
          minWidth: vertical ? 36 : (wide ? 68 : 56),
          onPressed: pageCount > 0 ? onJumpToPage : null,
        ),
        GlassIconButton(
          icon: vertical ? Icons.keyboard_arrow_down : Icons.chevron_right,
          tooltip: _tip('Next page', ReaderShortcutAction.nextPage),
          size: btnSize,
          iconSize: iconSize,
          onPressed: page < pageCount ? onNextPage : null,
        ),
      ],
      'zoom': [
        GlassIconButton(
          icon: Icons.remove,
          tooltip: _tip('Zoom out', ReaderShortcutAction.zoomOut),
          size: btnSize,
          iconSize: 17,
          onPressed: onZoomOut,
        ),
        if (!vertical && wide)
          ValueListenableBuilder<int>(
            valueListenable: zoomPercent,
            builder: (_, percent, _) => GlassPageChip(
              label: '$percent%',
              tooltip: _tip('Reset zoom', ReaderShortcutAction.resetZoom),
              minWidth: 50,
              onPressed: onResetZoom,
            ),
          ),
        GlassIconButton(
          icon: Icons.add,
          tooltip: _tip('Zoom in', ReaderShortcutAction.zoomIn),
          size: btnSize,
          iconSize: 17,
          onPressed: onZoomIn,
        ),
      ],
      if (wide)
        'fit': [
          GlassIconButton(
            icon: Icons.fit_screen_outlined,
            tooltip: 'Fit width',
            size: btnSize,
            iconSize: iconSize,
            selected: viewMode == ReaderViewMode.fitWidth,
            onPressed: () => onSetViewMode(ReaderViewMode.fitWidth),
          ),
          GlassIconButton(
            icon: Icons.crop_free,
            tooltip: 'Fit page',
            size: btnSize,
            iconSize: iconSize,
            selected: viewMode == ReaderViewMode.fitPage,
            onPressed: () => onSetViewMode(ReaderViewMode.fitPage),
          ),
        ],
      'rotate': [
        GlassIconButton(
          icon: Icons.rotate_left,
          tooltip: _tip(
            'Rotate counterclockwise',
            ReaderShortcutAction.rotateCounterclockwise,
          ),
          size: btnSize,
          iconSize: iconSize,
          onPressed: onRotateCcw,
        ),
        GlassIconButton(
          icon: Icons.rotate_right,
          tooltip: _tip(
            'Rotate clockwise',
            ReaderShortcutAction.rotateClockwise,
          ),
          size: btnSize,
          iconSize: iconSize,
          onPressed: onRotateCw,
        ),
      ],
      'turned': [
        if (rotationQuarterTurns != 0)
          GlassIconButton(
            icon: Icons.screen_rotation_alt,
            tooltip: 'Restore original orientation',
            size: btnSize,
            iconSize: 17,
            selected: true,
            onPressed: onResetRotation,
          ),
      ],
      'bookmark': [
        GlassIconButton(
          icon: currentPageBookmarked
              ? Icons.bookmark
              : Icons.bookmark_add_outlined,
          tooltip: _tip(
            currentPageBookmarked
                ? 'Remove bookmark on current page'
                : 'Add bookmark',
            ReaderShortcutAction.toggleBookmarkCurrentPage,
          ),
          size: btnSize,
          iconSize: iconSize,
          selected: currentPageBookmarked,
          onPressed: busy ? null : onToggleBookmarkCurrentPage,
        ),
      ],
      'bookmarks': [
        GlassIconButton(
          icon: Icons.bookmarks_outlined,
          tooltip: _tip('Bookmarks', ReaderShortcutAction.toggleBookmarkPanel),
          size: btnSize,
          iconSize: iconSize,
          selected: panelVisible,
          onPressed: onToggleBookmarkPanel,
        ),
      ],
      'search': [
        GlassIconButton(
          icon: Icons.search,
          tooltip: _tip('Search', ReaderShortcutAction.openSearch),
          size: btnSize,
          iconSize: iconSize,
          selected: searchVisible,
          onPressed: onToggleSearch,
        ),
      ],
      'markup': [
        GlassIconButton(
          icon: Icons.draw_outlined,
          tooltip: _tip('Markup tools', ReaderShortcutAction.toggleMarkup),
          size: btnSize,
          iconSize: iconSize,
          selected: markupActive,
          onPressed: onToggleMarkup,
        ),
      ],
      if (onToggleExplorer != null)
        'explorer': [
          GlassIconButton(
            icon: Icons.folder_outlined,
            tooltip: 'Mini Explorer (browse folders & open PDFs)',
            size: btnSize,
            iconSize: iconSize,
            selected: explorerVisible,
            onPressed: onToggleExplorer,
          ),
        ],
      'screenLight': [
        ScreenLightButtons(
          size: btnSize,
          iconSize: iconSize,
          vertical: vertical,
          onOpened: onMenuOpened,
          onClosed: onMenuClosed,
        ),
      ],
      if (onOpenReadingFilters != null)
        'filters': [_modeButton(btnSize, iconSize)],
      'save': [if (hasStagedBookmarkEdits) _saveMenu(context)],
      'theme': [
        GlassIconButton(
          icon: isDarkTheme
              ? Icons.light_mode_outlined
              : Icons.dark_mode_outlined,
          tooltip: isDarkTheme ? 'Switch to Light Mode' : 'Switch to Dark Mode',
          size: btnSize,
          iconSize: iconSize,
          onPressed: onToggleTheme,
        ),
      ],
      'fullScreen': [
        GlassIconButton(
          icon: immersive ? Icons.fullscreen_exit : Icons.fullscreen,
          tooltip: immersive
              ? _tip('Exit full screen', ReaderShortcutAction.escape)
              : _tip('Full screen', ReaderShortcutAction.toggleFullScreen),
          size: btnSize,
          iconSize: iconSize,
          selected: immersive,
          onPressed: onToggleImmersive,
        ),
      ],
      'bubble': [
        GlassIconButton(
          icon: Icons.close_fullscreen_rounded,
          tooltip: 'Collapse toolbar to floating bubble',
          size: btnSize,
          iconSize: 16.5,
          onPressed: onCollapseToBubble,
        ),
      ],
      if (onOpenSettings != null)
        'settings': [
          GlassIconButton(
            icon: Icons.settings_outlined,
            tooltip: _tip(
              'Settings & diagnostics',
              ReaderShortcutAction.openSettings,
            ),
            size: btnSize,
            iconSize: iconSize,
            onPressed: onOpenSettings,
          ),
        ],
      'more': [_moreMenu(context)],
      'close': [
        GlassIconButton(
          icon: Icons.close,
          tooltip: 'Close document',
          size: btnSize,
          iconSize: iconSize,
          onPressed: busy ? null : onCloseDocument,
        ),
      ],
    };
    final order = Preferences.instance.toolOrder;
    final names = {
      for (final name in order)
        if (parts.containsKey(name)) name,
      ...parts.keys,
    };
    final ends = {
      'history',
      'pages',
      wide ? 'fit' : 'zoom',
      rotationQuarterTurns == 0 ? 'rotate' : 'turned',
      'save',
    };
    final items = <Widget>[
      dragHandle,
      for (final name in names)
        if (shows(name) && parts[name]!.isNotEmpty) ...[
          _named(name, parts[name]!, vertical, scheme),
          if (order.isEmpty && ends.contains(name)) sep,
        ],
    ];

    final bar = GlassSurface(
      tier: GlassTier.clear,
      borderRadius: GlassTokens.toolbarRadius,
      elevation: 24,
      padding: vertical
          ? const EdgeInsets.symmetric(horizontal: 4, vertical: 6)
          : const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is ScrollStartNotification ||
              notification is ScrollUpdateNotification) {
            onScrollInteraction?.call();
          }
          return false;
        },
        child: SingleChildScrollView(
          scrollDirection: vertical ? Axis.vertical : Axis.horizontal,
          child: vertical
              ? Column(mainAxisSize: MainAxisSize.min, children: items)
              : Row(mainAxisSize: MainAxisSize.min, children: items),
        ),
      ),
    );
    final solid = Look.toolbarOpacity.value;
    return solid < 1 ? Opacity(opacity: solid.clamp(.2, 1), child: bar) : bar;
  }

  /// The buttons of a group, with its name below when that is chosen.
  Widget _named(
    String name,
    List<Widget> buttons,
    bool vertical,
    ColorScheme scheme,
  ) {
    final row = Flex(
      direction: vertical ? Axis.vertical : Axis.horizontal,
      mainAxisSize: MainAxisSize.min,
      children: buttons,
    );
    final label = toolbarButtons[name];
    if (label == null || !Look.buttonNames.value) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row,
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: vertical ? 56 : math.max(54, buttons.length * 42),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 9, color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  /// Opens the modes, or goes to the next one when that is chosen.
  Widget _modeButton(double size, double iconSize) {
    final cycles = Look.modeByTap.value && onNextMode != null;
    final button = GlassIconButton(
      icon: filterActive ? Icons.invert_colors : Icons.brightness_6_outlined,
      tooltip: 'PDF brightness & reading filters',
      size: size,
      iconSize: iconSize,
      selected: filterActive,
      onPressed: cycles ? onNextMode : onOpenReadingFilters,
    );
    if (!cycles) return button;
    return GestureDetector(
      onLongPress: onOpenReadingFilters,
      onSecondaryTap: onOpenReadingFilters,
      // Its text would come up in place of the modes.
      child: TooltipVisibility(visible: false, child: button),
    );
  }

  Widget _saveMenu(BuildContext context) => PopupMenuButton<String>(
    enabled: !busy,
    tooltip: tr('Save changes to PDF'),
    icon: Icon(
      Icons.save_outlined,
      size: 19,
      color: Theme.of(context).colorScheme.tertiary,
    ),
    onOpened: onMenuOpened,
    onCanceled: onMenuClosed,
    onSelected: (value) {
      onMenuClosed?.call();
      onSaveAction(value);
    },
    itemBuilder: (context) => [
      if (!readOnly)
        PopupMenuItem(
          value: 'save',
          child: Text(
            Platform.isWindows
                ? 'Save (update this PDF · Ctrl+S)'
                : 'Save (update this PDF)',
          ),
        ),
      PopupMenuItem(
        value: 'saveAs',
        child: Text(
          Platform.isWindows
              ? 'Save As… (choose destination & filename · Ctrl+Shift+S)'
              : 'Save As… (choose a file)',
        ),
      ),
      const PopupMenuItem(
        value: 'copy',
        child: Text('Save Copy (new file without overwriting)'),
      ),
    ],
  );

  Widget _moreMenu(BuildContext context) => PopupMenuButton<String>(
    tooltip: tr('More reading & toolbar settings'),
    icon: const Icon(Icons.more_horiz, size: 20),
    onOpened: onMenuOpened,
    onCanceled: onMenuClosed,
    onSelected: (value) {
      onMenuClosed?.call();
      switch (value) {
        case 'fitWidth':
          onSetViewMode(ReaderViewMode.fitWidth);
        case 'fitPage':
          onSetViewMode(ReaderViewMode.fitPage);
        case 'actual':
          onSetViewMode(ReaderViewMode.actualSize);
        case 'resetZoom':
          onResetZoom();
        case 'single':
          onToggleSinglePage();
        case 'resetRotation':
          onResetRotation();
        case 'exportMarkup':
          onExportMarkupPdf();
        case 'dockTop':
          onSetToolbarDock(ToolbarDock.top);
        case 'dockBottom':
          onSetToolbarDock(ToolbarDock.bottom);
        case 'dockLeft':
          onSetToolbarDock(ToolbarDock.left);
        case 'dockRight':
          onSetToolbarDock(ToolbarDock.right);
        case 'dockFloating':
          onSetToolbarDock(ToolbarDock.floating);
        case 'glass':
          onToggleGlass();
        case 'toolbarAutoHide':
          onOpenToolbarAutoHideSettings();
        case 'bookmarkAutoHide':
          onOpenBookmarkAutoHideSettings();
        case 'hideToolbar':
          onHideToolbar();
        case 'docInfo':
          onShowDocumentInfo?.call();
        case 'notifications':
          onOpenNotificationHistory?.call();
        case 'settings':
          onOpenSettings?.call();
        case 'about':
          onShowAbout();
        case 'allTools':
          onAllTools?.call();
        default:
          tools[int.parse(value)].onSelected?.call();
      }
    },
    itemBuilder: (context) => [
      if (!wide) ...[
        CheckedPopupMenuItem(
          value: 'fitWidth',
          checked: viewMode == ReaderViewMode.fitWidth,
          child: const Text('Fit width'),
        ),
        CheckedPopupMenuItem(
          value: 'fitPage',
          checked: viewMode == ReaderViewMode.fitPage,
          child: const Text('Fit page'),
        ),
      ],
      CheckedPopupMenuItem(
        value: 'actual',
        checked: viewMode == ReaderViewMode.actualSize,
        child: const Text('Actual size'),
      ),
      PopupMenuItem(
        value: 'resetZoom',
        child: Text(_tip('Reset zoom', ReaderShortcutAction.resetZoom)),
      ),
      CheckedPopupMenuItem(
        value: 'single',
        checked: singlePage,
        child: const Text('Single page mode'),
      ),
      if (rotationQuarterTurns != 0)
        const PopupMenuItem(
          value: 'resetRotation',
          child: Text('Restore original orientation'),
        ),
      for (final (index, tool) in tools.indexed)
        if (tool.onSelected == null)
          PopupMenuItem(
            enabled: false,
            height: 30,
            child: Text(
              tool.label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          )
        else if (tool.checked case final checked?)
          CheckedPopupMenuItem(
            value: '$index',
            checked: checked,
            child: Text(_toolLabel(tool)),
          )
        else
          PopupMenuItem(value: '$index', child: Text(_toolLabel(tool))),
      if (onAllTools != null)
        PopupMenuItem(
          value: 'allTools',
          child: Text(_tip('All tools…', ReaderShortcutAction.allTools)),
        ),
      const PopupMenuDivider(),
      if (onAllTools == null) ...[
        CheckedPopupMenuItem(
          value: 'dockTop',
          checked: dock == ToolbarDock.top,
          child: const Text('Dock toolbar: Top'),
        ),
        CheckedPopupMenuItem(
          value: 'dockBottom',
          checked: dock == ToolbarDock.bottom,
          child: const Text('Dock toolbar: Bottom'),
        ),
        CheckedPopupMenuItem(
          value: 'dockLeft',
          checked: dock == ToolbarDock.left,
          child: const Text('Dock toolbar: Left'),
        ),
        CheckedPopupMenuItem(
          value: 'dockRight',
          checked: dock == ToolbarDock.right,
          child: const Text('Dock toolbar: Right'),
        ),
        CheckedPopupMenuItem(
          value: 'dockFloating',
          checked: dock == ToolbarDock.floating,
          child: const Text('Float toolbar freely'),
        ),
        const PopupMenuDivider(),
      ],
      if (hasMarkupShapes)
        const PopupMenuItem(
          value: 'exportMarkup',
          child: Text('Export PDF with markup…'),
        ),
      if (onAllTools == null) ...[
        PopupMenuItem(
          value: 'toolbarAutoHide',
          child: Text(
            toolbarAutoHideEnabled
                ? 'Toolbar auto-hide (On)…'
                : 'Toolbar auto-hide (Off)…',
          ),
        ),
        PopupMenuItem(
          value: 'bookmarkAutoHide',
          child: Text(
            bookmarkAutoHideEnabled
                ? 'Bookmark panel auto-hide (On)…'
                : 'Bookmark panel auto-hide (Off)…',
          ),
        ),
        CheckedPopupMenuItem(
          value: 'glass',
          checked: glassMode == GlassMode.solid,
          child: const Text('Reduce transparency'),
        ),
      ],
      const PopupMenuItem(
        value: 'hideToolbar',
        child: Text('Hide toolbar temporarily'),
      ),
      if (onShowDocumentInfo != null ||
          onOpenNotificationHistory != null ||
          onOpenSettings != null) ...[
        const PopupMenuDivider(),
        if (onShowDocumentInfo != null)
          const PopupMenuItem(
            value: 'docInfo',
            child: Text('Document information…'),
          ),
        if (onOpenNotificationHistory != null)
          const PopupMenuItem(
            value: 'notifications',
            child: Text('Notification history…'),
          ),
        if (onOpenSettings != null)
          const PopupMenuItem(
            value: 'settings',
            child: Text('Settings & diagnostics…'),
          ),
      ],
      const PopupMenuDivider(),
      const PopupMenuItem(value: 'about', child: Text('About Readora')),
    ],
  );
}

/// Compact Liquid Glass markup sub-bar attached near the toolbar while markup
/// mode is active.
class MarkupToolBar extends StatelessWidget {
  const MarkupToolBar({
    super.key,
    required this.controller,
    required this.busy,
    required this.onExportPdf,
    required this.onExit,
    this.onEmbed,
  });

  final VoidCallback? onEmbed;
  final MarkupController controller;
  final bool busy;
  final VoidCallback onExportPdf;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final size = Platform.isAndroid ? GlassTokens.touchControlSize : 34.0;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => GlassSurface(
        tier: GlassTier.clear,
        borderRadius: 20,
        elevation: 20,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassIconButton(
                icon: Icons.near_me_outlined,
                tooltip: 'Select shape',
                size: size,
                iconSize: 18,
                selected: controller.tool == MarkupTool.select,
                onPressed: () => controller.setTool(MarkupTool.select),
              ),
              GlassIconButton(
                icon: Icons.crop_square,
                tooltip: 'Draw rectangle',
                size: size,
                iconSize: 18,
                selected: controller.tool == MarkupTool.rectangle,
                onPressed: () => controller.setTool(MarkupTool.rectangle),
              ),
              GlassIconButton(
                icon: Icons.circle_outlined,
                tooltip: 'Draw circle / ellipse',
                size: size,
                iconSize: 18,
                selected: controller.tool == MarkupTool.circle,
                onPressed: () => controller.setTool(MarkupTool.circle),
              ),
              GlassIconButton(
                icon: Icons.horizontal_rule,
                tooltip: 'Draw straight line',
                size: size,
                iconSize: 18,
                selected: controller.tool == MarkupTool.line,
                onPressed: () => controller.setTool(MarkupTool.line),
              ),
              GlassIconButton(
                icon: Icons.draw_outlined,
                tooltip: ReaderShortcuts.tooltip(
                  'Draw with the pen',
                  ReaderShortcutAction.pen,
                  showShortcut: !Platform.isAndroid,
                ),
                size: size,
                iconSize: 18,
                selected: controller.tool == MarkupTool.pen,
                onPressed: () => controller.setTool(MarkupTool.pen),
              ),
              GlassIconButton(
                icon: Icons.auto_fix_normal_outlined,
                tooltip: 'Erase parts of drawings',
                size: size,
                iconSize: 18,
                selected: controller.tool == MarkupTool.eraser,
                onPressed: () => controller.setTool(MarkupTool.eraser),
              ),
              const GlassSeparator(),
              for (final preset in MarkupPalette.defaults)
                _ColorDot(
                  color: Color(preset.argb),
                  name: preset.name,
                  selected: controller.colorValue == preset.argb,
                  onTap: () => controller.setColor(preset.argb),
                ),
              PopupMenuButton<int>(
                tooltip: tr('More colors'),
                padding: EdgeInsets.zero,
                onSelected: controller.setColor,
                itemBuilder: (context) => [
                  for (final preset in MarkupPalette.customSwatches)
                    PopupMenuItem(
                      value: preset.argb,
                      child: Row(
                        children: [
                          Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: Color(preset.argb),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(preset.name),
                        ],
                      ),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(
                    Icons.palette_outlined,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const GlassSeparator(),
              PopupMenuButton<double>(
                tooltip: tr('Stroke thickness'),
                padding: EdgeInsets.zero,
                onSelected: controller.setStrokeWidth,
                itemBuilder: (context) => [
                  for (final width in const [1.5, 2.0, 3.5, 5.0, 7.0])
                    CheckedPopupMenuItem(
                      value: width,
                      checked: (controller.strokeWidth - width).abs() < 0.1,
                      child: Text('${width.toStringAsFixed(1)} pt'),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.line_weight,
                        size: 17,
                        color: scheme.onSurface,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '${controller.strokeWidth.toStringAsFixed(1)} pt',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              GlassIconButton(
                icon: controller.filled
                    ? Icons.format_color_fill
                    : Icons.check_box_outline_blank,
                tooltip: controller.filled
                    ? 'Light fill: On'
                    : 'Light fill: Off',
                size: size,
                iconSize: 17,
                selected: controller.filled,
                onPressed: () => controller.setFilled(!controller.filled),
              ),
              const GlassSeparator(),
              GlassIconButton(
                icon: Icons.undo,
                tooltip: Platform.isAndroid ? 'Undo' : 'Undo (Ctrl+Z)',
                size: size,
                iconSize: 18,
                onPressed: controller.canUndo ? controller.undo : null,
              ),
              GlassIconButton(
                icon: Icons.redo,
                tooltip: Platform.isAndroid ? 'Redo' : 'Redo (Ctrl+Y)',
                size: size,
                iconSize: 18,
                onPressed: controller.canRedo ? controller.redo : null,
              ),
              GlassIconButton(
                icon: Icons.delete_outline,
                tooltip: 'Delete selected shape',
                size: size,
                iconSize: 18,
                onPressed: controller.selectedId != null
                    ? controller.deleteSelected
                    : null,
              ),
              if (controller.hasShapes && onEmbed != null)
                GlassIconButton(
                  icon: Icons.save_as_outlined,
                  tooltip: 'Put the drawings into this PDF',
                  size: size,
                  iconSize: 18,
                  onPressed: busy ? null : onEmbed,
                ),
              if (controller.hasShapes)
                GlassIconButton(
                  icon: Icons.ios_share_outlined,
                  tooltip: 'Export PDF with markup',
                  size: size,
                  iconSize: 18,
                  onPressed: busy ? null : onExportPdf,
                ),
              const GlassSeparator(),
              FilledButton.tonal(
                onPressed: onExit,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(52, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: const StadiumBorder(),
                ),
                child: const Text(
                  'Done',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: name,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: color.withValues(alpha: 0.45),
                        blurRadius: 6,
                      ),
                    ]
                  : null,
              border: Border.all(
                color: selected
                    ? scheme.onSurface
                    : Colors.white.withValues(alpha: .72),
                width: selected ? 2.4 : 1.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dedicated reveal target displayed when the toolbar is auto-hidden or
/// manually hidden (and clean-reading mode is not active).
class TopToolbarRevealTarget extends StatelessWidget {
  const TopToolbarRevealTarget({
    super.key,
    required this.onTap,
    this.autoHideEnabled = false,
    this.onDisableAutoHide,
    this.onOpenSettings,
    this.verticalBar = false,
  });

  final VoidCallback onTap;
  final bool autoHideEnabled;
  final VoidCallback? onDisableAutoHide;
  final VoidCallback? onOpenSettings;
  final bool verticalBar;

  Future<void> _showQuickMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(value: 'show', child: Text('Show reading toolbar')),
        if (autoHideEnabled && onDisableAutoHide != null)
          const PopupMenuItem(
            value: 'disableAutoHide',
            child: Text('Turn off toolbar auto-hide'),
          ),
        if (onOpenSettings != null)
          const PopupMenuItem(value: 'settings', child: Text('Open settings…')),
      ],
    );
    switch (choice) {
      case 'show':
        onTap();
      case 'disableAutoHide':
        onDisableAutoHide?.call();
      case 'settings':
        onOpenSettings?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasQuickMenu =
        (autoHideEnabled && onDisableAutoHide != null) ||
        onOpenSettings != null;
    final tip = hasQuickMenu
        ? 'Tap to show toolbar · Long-press or right-click for Settings / Auto-hide'
        : 'Show reading toolbar';
    return Semantics(
      button: true,
      label: tr('Show reading toolbar'),
      child: Tooltip(
        message: tip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onLongPressStart: hasQuickMenu
              ? (details) =>
                    unawaited(_showQuickMenu(context, details.globalPosition))
              : null,
          onSecondaryTapUp: hasQuickMenu
              ? (details) =>
                    unawaited(_showQuickMenu(context, details.globalPosition))
              : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
            child: GlassSurface(
              tier: GlassTier.clear,
              borderRadius: 999,
              blurSigma: 12,
              elevation: 10,
              padding: verticalBar
                  ? const EdgeInsets.symmetric(horizontal: 6, vertical: 20)
                  : const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
              child: Container(
                width: verticalBar ? 4 : 36,
                height: verticalBar ? 36 : 4,
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: .78),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
