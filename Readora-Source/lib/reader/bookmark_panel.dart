import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:pdfrx/pdfrx.dart';

import 'reader_shortcuts.dart';

import '../bookmarks/bookmark_destinations.dart';
import '../bookmarks/bookmark_move_engine.dart';
import '../core/fold_text.dart';
import '../ui/liquid_glass.dart';
import '../workspace/workspace_layout.dart';
import 'bookmark_tree_state.dart';
import '../ui/language.dart';

/// Signature for non-structural bookmark commands (`destination`, `add`,
/// `rename`, `delete`); the panel reports the requested command, outline path,
/// title, and stable bookmark ID upwards to the reader.
typedef BookmarkCommand = Future<void> Function(
  String action,
  List<int> path,
  String? title,
  String stableId,
);

/// Signature for Adobe Acrobat-style drag-and-drop and cut/paste bookmark
/// reorganization requests.
typedef BookmarkMoveCallback = Future<void> Function(
  List<String> sourceIds,
  String targetId,
  BookmarkDropPosition position,
);

/// Signature for single-bookmark structural actions (`up`, `down`, `indent`,
/// `outdent`, `moveToRoot`).
typedef BookmarkStructuralActionCallback = Future<void> Function(
  String action,
  String sourceId,
);

/// Which edge or corner of the floating bookmark panel is being dragged.
enum PanelResizeEdge {
  left,
  right,
  top,
  bottom,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
}

class _BookmarkDragData {
  const _BookmarkDragData({
    required this.ids,
    required this.primaryTitle,
    required this.totalDescendants,
  });

  final List<String> ids;
  final String primaryTitle;
  final int totalDescendants;
}

class _HoverDropTarget {
  const _HoverDropTarget({
    required this.targetId,
    required this.position,
    required this.valid,
    required this.targetDepth,
    this.reason,
  });

  final String targetId;
  final BookmarkDropPosition position;
  final bool valid;
  final int targetDepth;
  final String? reason;

  @override
  bool operator ==(Object other) =>
      other is _HoverDropTarget &&
      other.targetId == targetId &&
      other.position == position &&
      other.valid == valid &&
      other.targetDepth == targetDepth;

  @override
  int get hashCode => Object.hash(targetId, position, valid, targetDepth);
}

class _VisibleBookmarkRow {
  const _VisibleBookmarkRow({
    required this.node,
    required this.path,
    required this.depth,
    required this.siblingCount,
    required this.expanded,
    this.trail,
  });

  final BookmarkMoveNode<PdfOutlineNode> node;

  /// What a bookmark that the filter found is in. Null without a filter.
  final String? trail;
  final List<int> path;
  final int depth;
  final int siblingCount;
  final bool expanded;
}

/// Floating, freely resizable and repositionable Apple Liquid Glass bookmark
/// panel with Adobe Acrobat-style custom pointer-based hierarchical
/// drag-and-drop reorganization, multi-selection, adjustable font scaling,
/// persistent scroll offset, stable tree expansion state, and instant
/// destination-override awareness.
class BookmarkPanel extends StatefulWidget {
  const BookmarkPanel({
    super.key,
    required this.outline,
    this.bookmarkTree,
    required this.currentPage,
    required this.pageCount,
    required this.busy,
    required this.dirty,
    required this.floating,
    required this.compact,
    required this.width,
    required this.dock,
    required this.collapsed,
    required this.fontScale,
    required this.destinationOverrides,
    this.initialScrollOffset = 0,
    this.onScrollOffsetChanged,
    this.initialTreeState,
    this.onTreeStateChanged,
    this.onFontScaleChanged,
    this.onPointerEnter,
    this.onPointerExit,
    this.onInteraction,
    this.onMoveBookmarks,
    this.onStructuralAction,
    this.dragAndDropEnabled = true,
    this.onToggleDragAndDrop,
    this.canUndoMove = false,
    this.canRedoMove = false,
    this.onUndoMove,
    this.onRedoMove,
    this.selectedIds = const <String>{},
    this.onSelectionChanged,
    this.cutIds = const <String>[],
    this.onCutIdsChanged,
    this.onInvalidMoveFeedback,
    required this.onNavigate,
    required this.onCommand,
    required this.onAdd,
    required this.onClose,
    required this.onDock,
    required this.onToggleCollapse,
    required this.onMove,
    required this.onMoveEnd,
    required this.onResizeEdge,
    required this.onResizeEnd,
  });

  final List<PdfOutlineNode> outline;

  /// Optional session-stable bookmark tree produced by [BookmarkMoveEngine].
  /// When omitted, [BookmarkPanel] derives it from [outline] automatically.
  final List<BookmarkMoveNode<PdfOutlineNode>>? bookmarkTree;

  final int currentPage;
  final int pageCount;
  final bool busy;
  final bool dirty;
  final bool floating;
  final bool compact;
  final double width;
  final PanelDock dock;
  final bool collapsed;
  final BookmarkFontScale fontScale;

  /// Map of `stableBookmarkId -> oneBasedPage` persisted destination overrides.
  final Map<String, int> destinationOverrides;

  final double initialScrollOffset;
  final void Function(double offset)? onScrollOffsetChanged;
  final BookmarkTreeState? initialTreeState;
  final void Function(BookmarkTreeState state)? onTreeStateChanged;
  final void Function(BookmarkFontScale next)? onFontScaleChanged;
  final VoidCallback? onPointerEnter;
  final VoidCallback? onPointerExit;
  final VoidCallback? onInteraction;

  final BookmarkMoveCallback? onMoveBookmarks;
  final BookmarkStructuralActionCallback? onStructuralAction;
  final bool dragAndDropEnabled;
  final ValueChanged<bool>? onToggleDragAndDrop;
  final bool canUndoMove;
  final bool canRedoMove;
  final VoidCallback? onUndoMove;
  final VoidCallback? onRedoMove;
  final Set<String> selectedIds;
  final ValueChanged<Set<String>>? onSelectionChanged;
  final List<String> cutIds;
  final ValueChanged<List<String>>? onCutIdsChanged;
  final ValueChanged<String>? onInvalidMoveFeedback;

  final Future<void> Function(
    PdfOutlineNode node,
    List<int> path,
    String stableId,
  )
  onNavigate;
  final BookmarkCommand onCommand;
  final Future<void> Function() onAdd;
  final Future<void> Function() onClose;
  final Future<void> Function(PanelDock dock) onDock;
  final Future<void> Function() onToggleCollapse;
  final void Function(Offset delta) onMove;
  final VoidCallback onMoveEnd;
  final void Function(PanelResizeEdge edge, Offset delta) onResizeEdge;
  final VoidCallback onResizeEnd;

  @override
  State<BookmarkPanel> createState() => _BookmarkPanelState();
}

class _BookmarkPanelState extends State<BookmarkPanel> {
  static const double _dragStartSlop = 6.0;
  static const double _touchCancelSlop = 10.0;
  static const Duration _touchLongPressDelay = Duration(milliseconds: 320);

  late BookmarkTreeState _treeState;
  late final ScrollController _scrollController;
  final GlobalKey _listViewportKey = GlobalKey();
  final Map<String, GlobalKey> _rowKeys = <String, GlobalKey>{};
  final ValueNotifier<_HoverDropTarget?> _hoverTarget =
      ValueNotifier<_HoverDropTarget?>(null);
  final ValueNotifier<Offset> _dragPointerPosition = ValueNotifier<Offset>(
    Offset.zero,
  );

  List<BookmarkMoveNode<PdfOutlineNode>> _tree = const [];
  List<_VisibleBookmarkRow> _visibleRows = const [];
  Set<String> _draggingIds = const <String>{};
  Set<String> _localSelectedIds = <String>{};
  List<String> _localCutIds = const <String>[];
  String? _selectionAnchorId;
  bool _touchSelectionMode = false;
  bool _filterVisible = false;
  final TextEditingController _filterCtrl = TextEditingController();
  String _filterQuery = '';

  /// The titles without capitals and accents, by id, for the filter.
  Map<String, String> _foldedTitles = const {};
  Object? _foldedFor;

  /// The last bookmark that starts at or before the current page, and what it is in.
  String? _hereId;
  Set<String> _herePath = const {};

  /// The bookmark that the arrow keys are at.
  final FocusNode _listFocus = FocusNode(debugLabel: 'Bookmarks');
  String? _cursorId;
  bool _movedByKeys = false;

  String? _renamingId;
  final TextEditingController _renameCtrl = TextEditingController();
  final FocusNode _renameFocus = FocusNode();

  // Controlled pointer-based drag state machine (zero gesture-arena conflicts).
  int? _activePointerId;
  Offset? _pointerDownPosition;
  _VisibleBookmarkRow? _pointerDownRow;
  bool _pointerDownFromHandle = false;
  bool _pointerDownIsTouch = false;
  bool _isDragging = false;
  _BookmarkDragData? _activeDragData;
  OverlayEntry? _dragOverlayEntry;
  Timer? _longPressTimer;
  bool _globalRouteAttached = false;
  DateTime? _suppressTapUntil;

  Timer? _autoScrollTimer;
  double _autoScrollVelocity = 0;

  bool get _isTouchPlatform =>
      widget.compact ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  Set<String> get _selectedIds => widget.onSelectionChanged != null
      ? widget.selectedIds
      : _localSelectedIds;

  List<String> get _cutIds =>
      widget.onCutIdsChanged != null ? widget.cutIds : _localCutIds;

  void _setSelectedIds(Set<String> next) {
    if (widget.onSelectionChanged != null) {
      widget.onSelectionChanged!(next);
    } else {
      setState(() => _localSelectedIds = next);
    }
  }

  void _setCutIds(List<String> next) {
    if (widget.onCutIdsChanged != null) {
      widget.onCutIdsChanged!(next);
    } else {
      setState(() => _localCutIds = next);
    }
  }

  int? _effectivePage(BookmarkMoveNode<PdfOutlineNode> node) =>
      BookmarkDestinationMath.resolveEffectivePage(
        overridePage: widget.destinationOverrides[node.id],
        pdfDestPage: node.payload.dest?.pageNumber,
        pageCount: widget.pageCount > 0 ? widget.pageCount : 1000000,
      );

  void _findHere() {
    String? id;
    var best = 0;
    final above = <String>[];
    var path = const <String>{};
    void look(List<BookmarkMoveNode<PdfOutlineNode>> nodes) {
      for (final node in nodes) {
        above.add(node.id);
        final page = _effectivePage(node);
        // Of several on one page, the first is the chapter that it starts with.
        if (page != null && page <= widget.currentPage && page > best) {
          best = page;
          id = node.id;
          path = above.toSet();
        }
        look(node.children);
        above.removeLast();
      }
    }

    look(_tree);
    _hereId = id;
    _herePath = path;
  }

  List<OutlineNodeIdentity> _toIdentity(List<PdfOutlineNode> nodes) => nodes
      .map(
        (n) => OutlineNodeIdentity(
          title: n.title,
          pageNumber: n.dest?.pageNumber,
          children: _toIdentity(n.children),
        ),
      )
      .toList(growable: false);

  List<BookmarkMoveNode<PdfOutlineNode>> _deriveTree(
    List<PdfOutlineNode> nodes,
  ) {
    final ids = BookmarkTreeState.buildStableIds(_toIdentity(nodes));
    List<BookmarkMoveNode<PdfOutlineNode>> buildNodes(
      List<PdfOutlineNode> list,
      List<int> prefix,
    ) => [
      for (var i = 0; i < list.length; i++)
        BookmarkMoveNode<PdfOutlineNode>(
          id: ids[[...prefix, i].join('.')] ?? [...prefix, i].join('.'),
          title: list[i].title,
          payload: list[i],
          children: buildNodes(list[i].children, [...prefix, i]),
        ),
    ];
    return buildNodes(nodes, const []);
  }

  void _rebuildVisibleRows() {
    _tree = widget.bookmarkTree ?? _deriveTree(widget.outline);
    _findHere();
    final rows = <_VisibleBookmarkRow>[];
    final query = foldText(_filterQuery.trim()).text;
    if (query.isNotEmpty && !identical(_foldedFor, _tree)) {
      final titles = <String, String>{};
      void fold(List<BookmarkMoveNode<PdfOutlineNode>> nodes) {
        for (final node in nodes) {
          titles[node.id] = foldText(node.title).text;
          fold(node.children);
        }
      }

      fold(_tree);
      _foldedTitles = titles;
      _foldedFor = _tree;
    }
    void find(
      List<BookmarkMoveNode<PdfOutlineNode>> nodes,
      List<int> prefix,
      String trail,
    ) {
      for (final (i, node) in nodes.indexed) {
        final path = [...prefix, i];
        if (_foldedTitles[node.id]!.contains(query)) {
          rows.add(
            _VisibleBookmarkRow(
              node: node,
              path: path,
              depth: prefix.length,
              siblingCount: nodes.length,
              expanded: false,
              trail: trail,
            ),
          );
        }
        find(
          node.children,
          path,
          trail.isEmpty ? node.title : '$trail › ${node.title}',
        );
      }
    }

    void walk(
      List<BookmarkMoveNode<PdfOutlineNode>> nodes,
      List<int> prefix,
      int depth,
    ) {
      for (var i = 0; i < nodes.length; i++) {
        final node = nodes[i];
        final path = [...prefix, i];
        final open = _treeState.isExpanded(
          node.id,
          defaultExpanded: depth == 0 || _herePath.contains(node.id),
        );
        rows.add(
          _VisibleBookmarkRow(
            node: node,
            path: path,
            depth: depth,
            siblingCount: nodes.length,
            expanded: open,
          ),
        );
        if (node.children.isNotEmpty && open) {
          walk(node.children, path, depth + 1);
        }
      }
    }

    if (query.isEmpty) {
      walk(_tree, const [], 0);
    } else {
      find(_tree, const [], '');
    }
    final shown = {for (final row in rows) row.node.id};
    _rowKeys.removeWhere((id, _) => !shown.contains(id));
    _visibleRows = rows;
  }

  /// Scrolls to the current chapter, or to the closed branch that it is in.
  void _showHere() {
    if (_isDragging || _renamingId != null || _filterQuery.isNotEmpty) return;
    final index = _visibleRows.lastIndexWhere(
      (row) => _herePath.contains(row.node.id),
    );
    if (index >= 0) _showRow(index);
  }

  void _showRow(int index, [int tries = 4]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      if (index >= _visibleRows.length) return;
      final position = _scrollController.position;
      final row = _rowKeys[_visibleRows[index].node.id]?.currentContext
          ?.findRenderObject();
      if (row == null) {
        // It isn't built yet. Going to about where it is builds it.
        if (tries == 0) return;
        final length = position.maxScrollExtent + position.viewportDimension;
        _scrollController.jumpTo(
          (length * index / _visibleRows.length -
                  position.viewportDimension * .4)
              .clamp(0, position.maxScrollExtent),
        );
        _showRow(index, tries - 1);
        return;
      }
      final viewport = RenderAbstractViewport.maybeOf(row);
      if (viewport == null) return;
      final top = viewport.getOffsetToReveal(row, 0).offset;
      final bottom = viewport.getOffsetToReveal(row, 1).offset;
      if (position.pixels <= top && position.pixels >= bottom) return;
      final target = viewport
          .getOffsetToReveal(row, .4)
          .offset
          .clamp(0.0, position.maxScrollExtent);
      if (MediaQuery.disableAnimationsOf(context)) {
        _scrollController.jumpTo(target);
      } else {
        unawaited(
          _scrollController.animateTo(
            target,
            duration: MediaQuery.disableAnimationsOf(context)
                ? const Duration(milliseconds: 1)
                : const Duration(milliseconds: 160),
            curve: Curves.easeOut,
          ),
        );
      }
    });
  }

  // Keys --------------------------------------------------------------------

  KeyEventResult _onListKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _renamingId != null || _visibleRows.isEmpty) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final at = _visibleRows.indexWhere((row) => row.node.id == _cursorId);
    final row = at < 0 ? null : _visibleRows[at];
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _moveCursor(at + 1);
      case LogicalKeyboardKey.arrowUp:
        _moveCursor(at < 0 ? 0 : at - 1);
      case LogicalKeyboardKey.arrowRight when _movedByKeys && row != null:
        if (row.node.children.isEmpty || row.trail != null) break;
        row.expanded ? _moveCursor(at + 1) : _toggleBranch(row.node.id, false);
      case LogicalKeyboardKey.arrowLeft when _movedByKeys && row != null:
        if (row.expanded && row.node.children.isNotEmpty) {
          _toggleBranch(row.node.id, true);
        } else if (row.depth > 0 && row.trail == null) {
          _moveCursor(
            _visibleRows.lastIndexWhere((r) => r.depth < row.depth, at),
          );
        }
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter
          when row != null && event is KeyDownEvent:
        if (_effectivePage(row.node) != null) {
          unawaited(widget.onNavigate(row.node.payload, row.path, row.node.id));
        }
      case LogicalKeyboardKey.f2 when row != null && !widget.busy:
        _startRename(row);
      case LogicalKeyboardKey.delete
          when row != null && !widget.busy && event is KeyDownEvent:
        unawaited(_handleMenuAction('delete', row));
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _moveCursor(int index) {
    final next = index.clamp(0, _visibleRows.length - 1);
    widget.onInteraction?.call();
    setState(() {
      _cursorId = _visibleRows[next].node.id;
      _movedByKeys = true;
    });
    _selectionAnchorId = _cursorId;
    _setSelectedIds({_cursorId!});
    _showRow(next);
  }

  void _startRename(_VisibleBookmarkRow row) {
    setState(() {
      _renamingId = row.node.id;
      _renameCtrl.value = TextEditingValue(
        text: row.node.title,
        selection: TextSelection(
          baseOffset: 0,
          extentOffset: row.node.title.length,
        ),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _renameFocus.requestFocus();
    });
  }

  void _endRename(_VisibleBookmarkRow row, {required bool keep}) {
    if (_renamingId != row.node.id) return;
    setState(() => _renamingId = null);
    if (_renameFocus.hasFocus) _listFocus.requestFocus();
    final title = _renameCtrl.text.trim();
    if (!keep || title.isEmpty || title == row.node.title) return;
    unawaited(widget.onCommand('renamed', row.path, title, row.node.id));
  }

  Widget _renameField(_VisibleBookmarkRow row, TextStyle style) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (_, event) {
      if (event.logicalKey != LogicalKeyboardKey.escape) {
        return KeyEventResult.ignored;
      }
      if (event is KeyDownEvent) _endRename(row, keep: false);
      return KeyEventResult.handled;
    },
    onFocusChange: (focused) {
      if (!focused) _endRename(row, keep: true);
    },
    child: TextField(
      controller: _renameCtrl,
      focusNode: _renameFocus,
      style: style,
      decoration: const InputDecoration(
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      ),
      onSubmitted: (_) => _endRename(row, keep: true),
    ),
  );

  void _setAllExpanded(bool expand) {
    widget.onInteraction?.call();
    setState(() {
      void visit(List<BookmarkMoveNode<PdfOutlineNode>> nodes) {
        for (final node in nodes) {
          if (node.children.isNotEmpty) {
            _treeState.setExpanded(node.id, expand);
            visit(node.children);
          }
        }
      }

      visit(_tree);
      _rebuildVisibleRows();
    });
    widget.onTreeStateChanged?.call(
      BookmarkTreeState(
        expanded: _treeState.expanded,
        collapsed: _treeState.collapsed,
      ),
    );
  }

  bool get _hasExpandableNodes {
    bool check(List<BookmarkMoveNode<PdfOutlineNode>> nodes) {
      for (final node in nodes) {
        if (node.children.isNotEmpty) return true;
      }
      return false;
    }

    return check(_tree);
  }

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController(
      initialScrollOffset: widget.initialScrollOffset,
    );
    _listFocus.addListener(_focusChanged);
    _treeState = BookmarkTreeState(
      expanded: widget.initialTreeState?.expanded,
      collapsed: widget.initialTreeState?.collapsed,
    );
    _rebuildVisibleRows();
    _showHere();
  }

  void _focusChanged() {
    if (!_listFocus.hasFocus) _movedByKeys = false;
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant BookmarkPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTreeState != null &&
        (oldWidget.initialTreeState == null ||
            !identical(widget.initialTreeState, oldWidget.initialTreeState))) {
      _treeState = BookmarkTreeState(
        expanded: widget.initialTreeState!.expanded,
        collapsed: widget.initialTreeState!.collapsed,
      );
    }
    if (!widget.dragAndDropEnabled &&
        (_isDragging || _activePointerId != null)) {
      _resetPointerSession(notifyState: false);
    }
    if (!identical(widget.outline, oldWidget.outline) ||
        !identical(widget.bookmarkTree, oldWidget.bookmarkTree) ||
        widget.currentPage != oldWidget.currentPage ||
        !identical(
          widget.destinationOverrides,
          oldWidget.destinationOverrides,
        )) {
      final before = _hereId;
      _rebuildVisibleRows();
      if (_hereId != before) _showHere();
    }
  }

  @override
  void dispose() {
    _resetPointerSession(notifyState: false);
    _stopAutoScroll();
    _hoverTarget.dispose();
    _dragPointerPosition.dispose();
    _filterCtrl.dispose();
    _listFocus
      ..removeListener(_focusChanged)
      ..dispose();
    _renameCtrl.dispose();
    _renameFocus.dispose();
    if (_scrollController.hasClients) {
      widget.onScrollOffsetChanged?.call(_scrollController.offset);
    }
    _scrollController.dispose();
    super.dispose();
  }

  void _toggleBranch(String stableId, bool currentlyOpen) {
    widget.onInteraction?.call();
    setState(() {
      _treeState.setExpanded(stableId, !currentlyOpen);
      _rebuildVisibleRows();
    });
    widget.onTreeStateChanged?.call(
      BookmarkTreeState(
        expanded: _treeState.expanded,
        collapsed: _treeState.collapsed,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Controlled Pointer-Based Drag-and-Drop Engine
  // ---------------------------------------------------------------------------

  void _attachGlobalPointerRoute() {
    if (_globalRouteAttached) return;
    WidgetsBinding.instance.pointerRouter.addGlobalRoute(
      _handleGlobalPointerEvent,
    );
    _globalRouteAttached = true;
  }

  void _detachGlobalPointerRoute() {
    if (!_globalRouteAttached) return;
    WidgetsBinding.instance.pointerRouter.removeGlobalRoute(
      _handleGlobalPointerEvent,
    );
    _globalRouteAttached = false;
  }

  void _onRowPointerDown(
    PointerDownEvent event,
    _VisibleBookmarkRow row, {
    required bool fromHandle,
  }) {
    if (widget.busy ||
        !widget.dragAndDropEnabled ||
        widget.onMoveBookmarks == null) {
      return;
    }
    if (event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kPrimaryMouseButton) == 0) {
      return;
    }
    if (_activePointerId != null) return;

    final isTouch =
        event.kind != PointerDeviceKind.mouse &&
        event.kind != PointerDeviceKind.trackpad;

    _activePointerId = event.pointer;
    _pointerDownPosition = event.position;
    _pointerDownRow = row;
    _pointerDownFromHandle = fromHandle;
    _pointerDownIsTouch = isTouch;
    _attachGlobalPointerRoute();

    if (isTouch && !fromHandle) {
      _longPressTimer?.cancel();
      _longPressTimer = Timer(_touchLongPressDelay, () {
        if (!mounted || _activePointerId != event.pointer || _isDragging) {
          return;
        }
        unawaited(HapticFeedback.mediumImpact());
        _activateDrag(_pointerDownPosition ?? event.position);
      });
    }
  }

  void _handleGlobalPointerEvent(PointerEvent event) {
    if (event.pointer != _activePointerId) return;

    if (event is PointerMoveEvent) {
      if (!_isDragging) {
        final start = _pointerDownPosition;
        if (start == null) return;
        final distance = (event.position - start).distance;
        if (!_pointerDownIsTouch || _pointerDownFromHandle) {
          if (distance >= _dragStartSlop) {
            _activateDrag(event.position);
          }
        } else {
          // On touch row body before long-press triggers, moving cancels
          // long-press so ListView scrolls naturally.
          if (distance >= _touchCancelSlop) {
            _resetPointerSession();
          }
        }
        return;
      }

      _dragPointerPosition.value = event.position;
      _hitTestAndUpdateHover(event.position);
      _updateAutoScroll(event.position);
      return;
    }

    if (event is PointerUpEvent) {
      if (_isDragging) {
        // Re-evaluate hit test at the exact release position for precision.
        _hitTestAndUpdateHover(event.position);
        final drop = _hoverTarget.value;
        final dragData = _activeDragData;
        _suppressTapUntil = DateTime.now().add(
          const Duration(milliseconds: 260),
        );
        _resetPointerSession();
        if (drop != null && dragData != null) {
          if (drop.valid) {
            if (widget.onMoveBookmarks != null) {
              unawaited(
                widget.onMoveBookmarks!(
                  dragData.ids,
                  drop.targetId,
                  drop.position,
                ),
              );
            }
          } else if (drop.reason != null) {
            widget.onInvalidMoveFeedback?.call(drop.reason!);
          }
        }
      } else {
        _resetPointerSession();
      }
      return;
    }

    if (event is PointerCancelEvent) {
      _resetPointerSession();
    }
  }

  void _activateDrag(Offset globalPosition) {
    final row = _pointerDownRow;
    if (row == null || !mounted) return;
    _longPressTimer?.cancel();
    _longPressTimer = null;

    final data = _buildDragData(row.node);
    _activeDragData = data;
    _isDragging = true;
    _dragPointerPosition.value = globalPosition;
    widget.onInteraction?.call();

    _insertDragOverlay(data);
    setState(() => _draggingIds = data.ids.toSet());
    _hitTestAndUpdateHover(globalPosition);
  }

  void _insertDragOverlay(_BookmarkDragData data) {
    _removeDragOverlay();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _dragOverlayEntry = OverlayEntry(
      builder: (overlayContext) => ValueListenableBuilder<Offset>(
        valueListenable: _dragPointerPosition,
        builder: (context, pos, child) => Positioned(
          left: pos.dx + 14,
          top: pos.dy - 18,
          child: IgnorePointer(child: child),
        ),
        child: _dragFeedback(overlayContext, data),
      ),
    );
    overlay.insert(_dragOverlayEntry!);
  }

  void _removeDragOverlay() {
    _dragOverlayEntry?.remove();
    _dragOverlayEntry = null;
  }

  void _resetPointerSession({bool notifyState = true}) {
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _detachGlobalPointerRoute();
    _stopAutoScroll();
    _removeDragOverlay();

    final wasDragging = _isDragging || _draggingIds.isNotEmpty;
    _activePointerId = null;
    _pointerDownPosition = null;
    _pointerDownRow = null;
    _pointerDownFromHandle = false;
    _pointerDownIsTouch = false;
    _isDragging = false;
    _activeDragData = null;
    _hoverTarget.value = null;

    if (notifyState && mounted && wasDragging) {
      setState(() => _draggingIds = const <String>{});
    } else {
      _draggingIds = const <String>{};
    }
  }

  void _hitTestAndUpdateHover(Offset globalPosition) {
    final data = _activeDragData;
    if (data == null) {
      _hoverTarget.value = null;
      return;
    }

    final viewportBox =
        _listViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (viewportBox != null && viewportBox.hasSize) {
      final vpTopLeft = viewportBox.localToGlobal(Offset.zero);
      final vpRect = (vpTopLeft & viewportBox.size).inflate(28);
      if (!vpRect.contains(globalPosition)) {
        _hoverTarget.value = null;
        return;
      }
    }

    _VisibleBookmarkRow? matchedRow;
    RenderBox? matchedBox;
    Offset? matchedTopLeft;

    for (final row in _visibleRows) {
      final key = _rowKeys[row.node.id];
      final box = key?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || !box.attached) continue;
      final topLeft = box.localToGlobal(Offset.zero);
      final rect = topLeft & box.size;
      if (globalPosition.dy >= rect.top && globalPosition.dy <= rect.bottom) {
        matchedRow = row;
        matchedBox = box;
        matchedTopLeft = topLeft;
        break;
      }
    }

    if (matchedRow == null || matchedBox == null || matchedTopLeft == null) {
      _hoverTarget.value = null;
      return;
    }

    final localY = globalPosition.dy - matchedTopLeft.dy;
    final localX = globalPosition.dx - matchedTopLeft.dx;
    final indent = widget.fontScale.indentForDepth(
      matchedRow.depth,
      widget.width,
    );
    final pos = BookmarkDropHitTest.resolve(
      localY: localY,
      rowHeight: matchedBox.size.height,
      localX: localX,
      targetDepth: matchedRow.depth,
      rootGutterWidth: math.max(24.0, indent * 0.55),
    );
    final validation = BookmarkMoveEngine.validateMultiMove(
      _tree,
      data.ids,
      matchedRow.node.id,
      pos,
    );
    _hoverTarget.value = _HoverDropTarget(
      targetId: matchedRow.node.id,
      position: pos,
      valid: validation.isValid && !validation.isNoOp,
      targetDepth: matchedRow.depth,
      reason: validation.reason,
    );
  }

  void _updateAutoScroll(Offset globalPosition) {
    final renderBox =
        _listViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null ||
        !renderBox.hasSize ||
        !_scrollController.hasClients) {
      _stopAutoScroll();
      return;
    }
    final local = renderBox.globalToLocal(globalPosition);
    final height = renderBox.size.height;
    const edgeZone = 44.0;

    if (local.dy < edgeZone && local.dy >= -24) {
      final strength = ((edgeZone - local.dy) / edgeZone).clamp(0.15, 1.0);
      _autoScrollVelocity = -12.0 * strength;
      _ensureAutoScrollTimer();
    } else if (local.dy > height - edgeZone && local.dy <= height + 24) {
      final strength = ((local.dy - (height - edgeZone)) / edgeZone).clamp(
        0.15,
        1.0,
      );
      _autoScrollVelocity = 12.0 * strength;
      _ensureAutoScrollTimer();
    } else {
      _stopAutoScroll();
    }
  }

  void _ensureAutoScrollTimer() {
    _autoScrollTimer ??= Timer.periodic(const Duration(milliseconds: 28), (_) {
      if (!_scrollController.hasClients || _autoScrollVelocity == 0) return;
      final pos = _scrollController.position;
      final next = (pos.pixels + _autoScrollVelocity).clamp(
        pos.minScrollExtent,
        pos.maxScrollExtent,
      );
      if (next != pos.pixels) {
        _scrollController.jumpTo(next);
        if (_isDragging) {
          _hitTestAndUpdateHover(_dragPointerPosition.value);
        }
      }
    });
  }

  void _stopAutoScroll() {
    _autoScrollVelocity = 0;
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
  }

  _BookmarkDragData _buildDragData(BookmarkMoveNode<PdfOutlineNode> node) {
    final currentSel = _selectedIds;
    final rawIds = currentSel.contains(node.id)
        ? currentSel.toList()
        : <String>[node.id];
    final normalized = BookmarkMoveEngine.normalizeSelection(_tree, rawIds);
    final ids = normalized.isEmpty ? <String>[node.id] : normalized;
    final totalDesc = ids.length == 1 ? node.descendantCount : 0;
    return _BookmarkDragData(
      ids: ids,
      primaryTitle: node.title,
      totalDescendants: totalDesc,
    );
  }

  void _handleRowTap(_VisibleBookmarkRow row) {
    final suppressUntil = _suppressTapUntil;
    if (suppressUntil != null && DateTime.now().isBefore(suppressUntil)) {
      return;
    }
    if (_isDragging) return;
    widget.onInteraction?.call();
    _cursorId = row.node.id;
    _movedByKeys = false;
    if (!_isTouchPlatform) _listFocus.requestFocus();
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    final isCtrl =
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight);
    final isShift =
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);

    if (_touchSelectionMode || isCtrl) {
      final next = Set<String>.from(_selectedIds);
      if (!next.add(row.node.id)) {
        next.remove(row.node.id);
      }
      _selectionAnchorId = row.node.id;
      if (next.isEmpty) {
        setState(() => _touchSelectionMode = false);
      }
      _setSelectedIds(next);
      return;
    }

    if (isShift && _selectionAnchorId != null) {
      final anchorIdx = _visibleRows.indexWhere(
        (r) => r.node.id == _selectionAnchorId,
      );
      final targetIdx = _visibleRows.indexWhere(
        (r) => r.node.id == row.node.id,
      );
      if (anchorIdx >= 0 && targetIdx >= 0) {
        final start = math.min(anchorIdx, targetIdx);
        final end = math.max(anchorIdx, targetIdx);
        final range = <String>{
          for (var i = start; i <= end; i++) _visibleRows[i].node.id,
        };
        _setSelectedIds(range);
        return;
      }
    }

    _selectionAnchorId = row.node.id;
    _setSelectedIds(<String>{row.node.id});
    final destPage = _effectivePage(row.node);
    if (destPage != null) {
      widget.onNavigate(row.node.payload, row.path, row.node.id);
    }
  }

  List<PopupMenuEntry<String>> _buildMenuItems(
    _VisibleBookmarkRow row,
    List<String> cutIds,
  ) {
    final path = row.path;
    final canPaste =
        cutIds.isNotEmpty &&
        widget.onMoveBookmarks != null &&
        BookmarkMoveEngine.validateMultiMove(
          _tree,
          cutIds,
          row.node.id,
          BookmarkDropPosition.after,
        ).isValid;
    final canPasteInto =
        cutIds.isNotEmpty &&
        widget.onMoveBookmarks != null &&
        BookmarkMoveEngine.validateMultiMove(
          _tree,
          cutIds,
          row.node.id,
          BookmarkDropPosition.into,
        ).isValid;

    return [
      const PopupMenuItem(
        value: 'destination',
        child: Text('Set to current page'),
      ),
      const PopupMenuItem(value: 'add', child: Text('Add nested bookmark')),
      const PopupMenuItem(value: 'rename', child: Text('Rename')),
      if (widget.onStructuralAction != null)
        const PopupMenuItem(value: 'color', child: Text('Color…')),
      const PopupMenuDivider(),
      if (path.last > 0)
        const PopupMenuItem(value: 'up', child: Text('Move up')),
      if (path.last + 1 < row.siblingCount)
        const PopupMenuItem(value: 'down', child: Text('Move down')),
      if (path.last > 0 && widget.onStructuralAction != null)
        const PopupMenuItem(
          value: 'indent',
          child: Text('Nest under previous'),
        ),
      if (row.depth > 1 && widget.onStructuralAction != null)
        const PopupMenuItem(
          value: 'outdent',
          child: Text('Move out one level'),
        ),
      if (row.depth > 0 && widget.onStructuralAction != null)
        const PopupMenuItem(
          value: 'moveToRoot',
          child: Text('Move to top level'),
        ),
      if (widget.onMoveBookmarks != null) ...[
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'cut', child: Text('Cut')),
        if (canPaste) ...[
          const PopupMenuItem(
            value: 'pasteBefore',
            child: Text('Paste before'),
          ),
          const PopupMenuItem(value: 'pasteAfter', child: Text('Paste after')),
        ],
        if (canPasteInto)
          const PopupMenuItem(
            value: 'pasteInto',
            child: Text('Paste as child'),
          ),
        PopupMenuItem(
          value: 'multiSelect',
          child: Text(
            _touchSelectionMode ? 'Done selecting' : 'Select multiple',
          ),
        ),
      ],
      if (widget.onStructuralAction != null &&
          (row.siblingCount > 1 || row.node.children.length > 1)) ...[
        const PopupMenuDivider(),
        if (row.node.children.length > 1)
          const PopupMenuItem(
            value: 'sortInside',
            child: Text('Sort those inside by page'),
          ),
        if (row.siblingCount > 1)
          const PopupMenuItem(
            value: 'sortLevel',
            child: Text('Sort this level by page'),
          ),
      ],
      const PopupMenuDivider(),
      const PopupMenuItem(value: 'delete', child: Text('Delete')),
    ];
  }

  Future<void> _handleMenuAction(String action, _VisibleBookmarkRow row) async {
    widget.onInteraction?.call();
    switch (action) {
      case 'rename':
        _startRename(row);
      case 'sortInside':
      case 'sortLevel':
      case 'up':
      case 'down':
      case 'indent':
      case 'outdent':
      case 'moveToRoot':
      case 'color':
        if (widget.onStructuralAction != null) {
          await widget.onStructuralAction!(action, row.node.id);
        } else {
          await widget.onCommand(action, row.path, row.node.title, row.node.id);
        }
      case 'cut':
        final currentSel = _selectedIds;
        final toCut = currentSel.contains(row.node.id)
            ? BookmarkMoveEngine.normalizeSelection(_tree, currentSel)
            : <String>[row.node.id];
        _setCutIds(toCut);
      case 'pasteBefore':
        final toPaste = List<String>.of(_cutIds);
        if (toPaste.isNotEmpty && widget.onMoveBookmarks != null) {
          await widget.onMoveBookmarks!(
            toPaste,
            row.node.id,
            BookmarkDropPosition.before,
          );
          _setCutIds(const []);
        }
      case 'pasteAfter':
        final toPaste = List<String>.of(_cutIds);
        if (toPaste.isNotEmpty && widget.onMoveBookmarks != null) {
          await widget.onMoveBookmarks!(
            toPaste,
            row.node.id,
            BookmarkDropPosition.after,
          );
          _setCutIds(const []);
        }
      case 'pasteInto':
        final toPaste = List<String>.of(_cutIds);
        if (toPaste.isNotEmpty && widget.onMoveBookmarks != null) {
          await widget.onMoveBookmarks!(
            toPaste,
            row.node.id,
            BookmarkDropPosition.into,
          );
          _setCutIds(const []);
        }
      case 'multiSelect':
        setState(() {
          _touchSelectionMode = !_touchSelectionMode;
          if (_touchSelectionMode) {
            _setSelectedIds({..._selectedIds, row.node.id});
          } else {
            _setSelectedIds(const <String>{});
          }
        });
      default:
        await widget.onCommand(
          action,
          row.path,
          action == 'add' ? null : row.node.title,
          row.node.id,
        );
    }
  }

  Future<void> _showContextMenuAt(
    BuildContext context,
    Offset globalPosition,
    _VisibleBookmarkRow row,
  ) async {
    if (widget.busy) return;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final items = _buildMenuItems(row, _cutIds);
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: items,
    );
    if (selected != null && mounted) {
      await _handleMenuAction(selected, row);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.collapsed && !widget.compact) return _rail(context);

    final edgeThickness = widget.compact ? 18.0 : 8.0;
    final cornerSize = widget.compact ? 28.0 : 16.0;

    return MouseRegion(
      onEnter: (_) => widget.onPointerEnter?.call(),
      onExit: (_) => widget.onPointerExit?.call(),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => widget.onInteraction?.call(),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: GlassSurface(
                tier: GlassTier.frosted,
                borderRadius: widget.compact ? 24 : GlassTokens.panelRadius,
                elevation: 26,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.compact) _mobileGrabPill(context),
                    _header(context),
                    if (_filterVisible && _tree.isNotEmpty)
                      _filterStrip(context),
                    if (_selectedIds.length > 1 || _cutIds.isNotEmpty)
                      _selectionStatusStrip(context),
                    if (widget.dirty) _dirtyStrip(context),
                    Container(
                      height: 1,
                      color: Theme.of(context).colorScheme.outlineVariant
                          .withValues(alpha: .48),
                    ),
                    Expanded(
                      child: _tree.isEmpty
                          ? _emptyState(context)
                          : (_visibleRows.isEmpty && _filterQuery.isNotEmpty)
                          ? _emptyFilterState(context)
                          : _outlineList(context),
                    ),
                  ],
                ),
              ),
            ),
            // 4-edge + 4-corner floating resize handles (Windows & Android)
            if (widget.floating) ...[
              Positioned(
                left: cornerSize,
                right: cornerSize,
                top: 0,
                height: edgeThickness,
                child: _resizeZone(
                  PanelResizeEdge.top,
                  SystemMouseCursors.resizeRow,
                ),
              ),
              Positioned(
                left: cornerSize,
                right: cornerSize,
                bottom: 0,
                height: edgeThickness,
                child: _resizeZone(
                  PanelResizeEdge.bottom,
                  SystemMouseCursors.resizeRow,
                ),
              ),
              Positioned(
                top: cornerSize,
                bottom: cornerSize,
                left: 0,
                width: edgeThickness,
                child: _resizeZone(
                  PanelResizeEdge.left,
                  SystemMouseCursors.resizeColumn,
                ),
              ),
              Positioned(
                top: cornerSize,
                bottom: cornerSize,
                right: 0,
                width: edgeThickness,
                child: _resizeZone(
                  PanelResizeEdge.right,
                  SystemMouseCursors.resizeColumn,
                  showGrip: !widget.compact,
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                width: cornerSize,
                height: cornerSize,
                child: _resizeZone(
                  PanelResizeEdge.topLeft,
                  SystemMouseCursors.resizeUpLeftDownRight,
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                width: cornerSize,
                height: cornerSize,
                child: _resizeZone(
                  PanelResizeEdge.topRight,
                  SystemMouseCursors.resizeUpRightDownLeft,
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                width: cornerSize,
                height: cornerSize,
                child: _resizeZone(
                  PanelResizeEdge.bottomLeft,
                  SystemMouseCursors.resizeUpRightDownLeft,
                ),
              ),
              Positioned(
                bottom: 0,
                right: 0,
                width: cornerSize,
                height: cornerSize,
                child: _resizeZone(
                  PanelResizeEdge.bottomRight,
                  SystemMouseCursors.resizeUpLeftDownRight,
                  showCornerIndicator: true,
                ),
              ),
            ] else if (!widget.compact)
              Positioned(
                top: 52,
                bottom: 8,
                left: widget.dock == PanelDock.right ? 0 : null,
                right: widget.dock == PanelDock.right ? null : 0,
                width: 10,
                child: _resizeZone(
                  widget.dock == PanelDock.right
                      ? PanelResizeEdge.left
                      : PanelResizeEdge.right,
                  SystemMouseCursors.resizeColumn,
                  showGrip: true,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _selectionStatusStrip(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selCount = _selectedIds.length;
    final cutCount = _cutIds.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 8, 6),
      child: Row(
        children: [
          if (selCount > 1)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$selCount selected · drag to move',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ),
          if (selCount > 1 && cutCount > 0) const SizedBox(width: 6),
          if (cutCount > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: scheme.secondary.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$cutCount cut · right-click or Ctrl+V to paste',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: scheme.secondary,
                ),
              ),
            ),
          const Spacer(),
          InkWell(
            onTap: () {
              setState(() => _touchSelectionMode = false);
              _setSelectedIds(const <String>{});
              _setCutIds(const <String>[]);
            },
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                Icons.close,
                size: 14,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileGrabPill(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onPanUpdate: (details) {
      widget.onInteraction?.call();
      widget.onMove(details.delta);
    },
    onPanEnd: (_) => widget.onMoveEnd(),
    child: Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 2),
      child: Center(
        child: Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.onSurfaceVariant
                .withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    ),
  );

  Widget _resizeZone(
    PanelResizeEdge edge,
    MouseCursor cursor, {
    bool showGrip = false,
    bool showCornerIndicator = false,
  }) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant
        .withValues(alpha: .55);
    return MouseRegion(
      cursor: cursor,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) {
          widget.onInteraction?.call();
          widget.onResizeEdge(edge, details.delta);
        },
        onPanEnd: (_) => widget.onResizeEnd(),
        child: showCornerIndicator
            ? Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(
                    Icons.open_in_full_rounded,
                    size: widget.compact ? 14 : 11,
                    color: color,
                  ),
                ),
              )
            : showGrip
            ? Center(
                child: Container(
                  width: 3,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              )
            : const SizedBox.expand(),
      ),
    );
  }

  Widget _rail(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GlassSurface(
      tier: GlassTier.frosted,
      child: Column(
        children: [
          IconButton(
            tooltip: tr('Expand bookmarks'),
            onPressed: widget.onToggleCollapse,
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: tr('Add bookmark'),
            onPressed: widget.busy ? null : widget.onAdd,
            icon: const Icon(Icons.add),
          ),
          IconButton(
            tooltip: tr(
              ReaderShortcuts.tooltip(
                'Collapse to bubble',
                ReaderShortcutAction.toggleBookmarkPanel,
              ),
            ),
            onPressed: widget.onClose,
            icon: const Icon(Icons.close),
          ),
          const Expanded(
            child: Center(
              child: RotatedBox(
                quarterTurns: 3,
                child: Text('Bookmarks', overflow: TextOverflow.ellipsis),
              ),
            ),
          ),
          Icon(
            Icons.bookmarks_outlined,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _fontScaleControls(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = GlassColors.of(context, tier: GlassTier.ambient);
    return Container(
      decoration: BoxDecoration(
        color: colors.pillFill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: tr('Decrease bookmark text size'),
            child: InkWell(
              onTap: widget.fontScale.canDecrease
                  ? () {
                      widget.onInteraction?.call();
                      widget.onFontScaleChanged?.call(widget.fontScale.smaller);
                    }
                  : null,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                child: Text(
                  'A-',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: widget.fontScale.canDecrease
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant.withValues(alpha: 0.4),
                  ),
                ),
              ),
            ),
          ),
          Container(
            width: 1,
            height: 12,
            color: scheme.outlineVariant.withValues(alpha: 0.5),
          ),
          Tooltip(
            message: tr('Increase bookmark text size'),
            child: InkWell(
              onTap: widget.fontScale.canIncrease
                  ? () {
                      widget.onInteraction?.call();
                      widget.onFontScaleChanged?.call(widget.fontScale.larger);
                    }
                  : null,
              borderRadius: BorderRadius.circular(999),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                child: Text(
                  'A+',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: widget.fontScale.canIncrease
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant.withValues(alpha: 0.4),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final titleArea = Row(
      children: [
        if (widget.floating)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 4, 8),
            child: Icon(
              Icons.drag_indicator,
              size: 17,
              color: scheme.onSurfaceVariant,
            ),
          )
        else
          const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Bookmarks',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.15,
              color: scheme.onSurface,
            ),
          ),
        ),
      ],
    );

    // Narrow panels get a second row, so that the title and the buttons all fit.
    final twoRows = widget.compact || widget.width < 440;
    final title = Expanded(
      child: widget.floating
          ? Tooltip(
              message: tr('Drag to move bookmarks panel'),
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (details) {
                    widget.onInteraction?.call();
                    widget.onMove(details.delta);
                  },
                  onPanEnd: (_) => widget.onMoveEnd(),
                  child: titleArea,
                ),
              ),
            )
          : titleArea,
    );
    final tools = [
      if (widget.canUndoMove || widget.canRedoMove) ...[
        GlassIconButton(
          icon: Icons.undo,
          tooltip: ReaderShortcuts.tooltip(
            'Undo bookmark move',
            ReaderShortcutAction.undoMarkup,
          ),
          size: 30,
          iconSize: 16,
          onPressed: widget.canUndoMove && !widget.busy
              ? widget.onUndoMove
              : null,
        ),
        GlassIconButton(
          icon: Icons.redo,
          tooltip: ReaderShortcuts.tooltip(
            'Redo bookmark move',
            ReaderShortcutAction.redoMarkup,
          ),
          size: 30,
          iconSize: 16,
          onPressed: widget.canRedoMove && !widget.busy
              ? widget.onRedoMove
              : null,
        ),
      ],
      if (widget.onToggleDragAndDrop != null) ...[
        GlassIconButton(
          icon: Icons.swap_vert_rounded,
          selected: widget.dragAndDropEnabled,
          tooltip: widget.dragAndDropEnabled
              ? 'Disable bookmark drag & drop'
              : 'Enable bookmark drag & drop',
          size: 32,
          iconSize: 18,
          onPressed: widget.busy
              ? null
              : () {
                  widget.onInteraction?.call();
                  widget.onToggleDragAndDrop!(!widget.dragAndDropEnabled);
                },
        ),
        const SizedBox(width: 2),
      ],
      if (_tree.isNotEmpty)
        GlassIconButton(
          icon: _filterVisible ? Icons.filter_alt : Icons.search,
          selected: _filterVisible || _filterQuery.isNotEmpty,
          tooltip: _filterVisible ? 'Hide filter' : 'Filter bookmarks',
          size: 30,
          iconSize: 16,
          onPressed: () {
            widget.onInteraction?.call();
            setState(() {
              _filterVisible = !_filterVisible;
              if (!_filterVisible && _filterQuery.isNotEmpty) {
                _filterQuery = '';
                _filterCtrl.clear();
                _rebuildVisibleRows();
              }
            });
          },
        ),
      if (_hasExpandableNodes)
        GlassIconButton(
          icon: Icons.unfold_more_rounded,
          tooltip: 'Expand all branches',
          size: 30,
          iconSize: 16,
          onPressed: () => _setAllExpanded(true),
        ),
      if (_hasExpandableNodes)
        GlassIconButton(
          icon: Icons.unfold_less_rounded,
          tooltip: 'Collapse all branches',
          size: 30,
          iconSize: 16,
          onPressed: () => _setAllExpanded(false),
        ),
      _fontScaleControls(context),
      const SizedBox(width: 2),
    ];
    final always = [
      GlassIconButton(
        icon: Icons.add,
        tooltip: 'Add bookmark at current page',
        size: 32,
        iconSize: 18,
        onPressed: widget.busy ? null : widget.onAdd,
      ),
      GlassIconButton(
        icon: Icons.close_fullscreen_rounded,
        tooltip: ReaderShortcuts.tooltip(
          'Collapse to bookmark bubble',
          ReaderShortcutAction.toggleBookmarkPanel,
        ),
        size: 32,
        iconSize: 16,
        onPressed: widget.onClose,
      ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(4, widget.compact ? 2 : 6, 4, 4),
      child: twoRows
          ? Column(
              children: [
                Row(children: [title, ...always]),
                Align(
                  alignment: Alignment.centerRight,
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: tools,
                  ),
                ),
              ],
            )
          : Row(children: [title, ...tools, ...always]),
    );
  }

  Widget _dirtyStrip(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
    child: Row(
      children: [
        Icon(
          Icons.circle,
          size: 7,
          color: Theme.of(context).colorScheme.tertiary,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            'Bookmark edits saved locally · Save PDF to embed',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.tertiary,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _filterStrip(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowDown): () {
            if (_visibleRows.isEmpty) return;
            _listFocus.requestFocus();
            _moveCursor(0);
          },
        },
        child: TextField(
          controller: _filterCtrl,
          style: const TextStyle(fontSize: 12.5),
          decoration: InputDecoration(
            isDense: true,
            hintText: tr('Filter bookmarks…'),
            prefixIcon: const Icon(Icons.search, size: 16),
            suffixIcon: _filterQuery.isNotEmpty
                ? IconButton(
                    tooltip: tr('Clear filter'),
                    icon: const Icon(Icons.close, size: 15),
                    onPressed: () {
                      setState(() {
                        _filterCtrl.clear();
                        _filterQuery = '';
                        _rebuildVisibleRows();
                      });
                    },
                  )
                : null,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 7,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
          ),
          onChanged: (value) {
            widget.onInteraction?.call();
            setState(() {
              _filterQuery = value;
              _rebuildVisibleRows();
            });
          },
        ),
      ),
    );
  }

  Widget _emptyFilterState(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off_rounded,
              size: 28,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 8),
            Text(
              'No bookmarks match "$_filterQuery".',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () => setState(() {
                _filterCtrl.clear();
                _filterQuery = '';
                _rebuildVisibleRows();
              }),
              child: const Text('Clear filter'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bookmarks_outlined,
              size: 30,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(height: 10),
            Text(
              'No native bookmarks found in this PDF.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              onPressed: widget.busy ? null : widget.onAdd,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add bookmark here'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _outlineList(BuildContext context) => Material(
    key: _listViewportKey,
    type: MaterialType.transparency,
    child: NotificationListener<ScrollEndNotification>(
      onNotification: (notification) {
        widget.onScrollOffsetChanged?.call(notification.metrics.pixels);
        return false;
      },
      child: Focus(
        focusNode: _listFocus,
        onKeyEvent: _onListKey,
        child: Scrollbar(
          controller: _scrollController,
          child: ListView.builder(
            controller: _scrollController,
            physics: _isDragging ? const NeverScrollableScrollPhysics() : null,
            padding: const EdgeInsets.fromLTRB(8, 6, 10, 20),
            itemCount: _visibleRows.length,
            itemBuilder: (context, index) =>
                _rowItem(context, _visibleRows[index]),
          ),
        ),
      ),
    ),
  );

  Widget _dragFeedback(BuildContext context, _BookmarkDragData data) {
    final scheme = Theme.of(context).colorScheme;
    final maxWidth = math.min(math.max(180.0, widget.width - 28), 290.0);
    return Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: GlassSurface(
          tier: GlassTier.clear,
          borderRadius: 14,
          elevation: 20,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.bookmark, size: 15, color: scheme.primary),
              const SizedBox(width: 8),
              Flexible(
                child: Text.own(
                  data.ids.length > 1
                      ? '${data.primaryTitle} (+${data.ids.length - 1})'
                      : data.primaryTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: widget.fontScale.fontSize,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              if (data.ids.length > 1) ...[
                const SizedBox(width: 8),
                _badgePill(context, '${data.ids.length} items'),
              ] else if (data.totalDescendants > 0) ...[
                const SizedBox(width: 8),
                _badgePill(context, '+${data.totalDescendants}'),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _badgePill(BuildContext context, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: scheme.primary,
        ),
      ),
    );
  }

  Widget _insertionLine(
    BuildContext context, {
    required double indent,
    required bool isRootLevel,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final left = isRootLevel ? 4.0 : 8.0 + indent;
    return Padding(
      padding: EdgeInsets.only(left: left, right: 6),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: scheme.primary,
              shape: BoxShape.circle,
            ),
          ),
          Expanded(
            child: Container(
              height: 2.5,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          if (isRootLevel) ...[
            const SizedBox(width: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Top level',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: scheme.onPrimary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _rowTitle(
    _VisibleBookmarkRow row,
    ColorScheme scheme,
    TextStyle style,
  ) {
    if (_renamingId == row.node.id) return _renameField(row, style);
    final title = Text.own(
      row.node.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final trail = row.trail;
    if (trail == null || trail.isEmpty) return title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        Text.own(
          trail,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _rowItem(BuildContext context, _VisibleBookmarkRow row) {
    final scheme = Theme.of(context).colorScheme;
    final colors = GlassColors.of(context, tier: GlassTier.frosted);
    final node = row.node;
    final destPage = _effectivePage(node);
    final current =
        destPage != null &&
        (destPage == widget.currentPage || node.id == _hereId);
    final atCursor = _listFocus.hasFocus && node.id == _cursorId;
    final hasChildren = node.children.isNotEmpty;
    final scale = widget.fontScale;
    final indent = row.trail != null
        ? 0.0
        : scale.indentForDepth(row.depth, widget.width);
    final isSelected = _selectedIds.contains(node.id);
    final isCut = _cutIds.contains(node.id);
    final isDraggingSelf = _draggingIds.contains(node.id);
    final canDrag =
        !widget.busy &&
        widget.dragAndDropEnabled &&
        widget.onMoveBookmarks != null;
    final rowKey = _rowKeys.putIfAbsent(node.id, GlobalKey.new);

    return KeyedSubtree(
      key: rowKey,
      child: ValueListenableBuilder<_HoverDropTarget?>(
        valueListenable: _hoverTarget,
        builder: (context, hover, _) {
          final isHoveredTarget = hover != null && hover.targetId == node.id;
          final isNestHighlight =
              isHoveredTarget &&
              hover.valid &&
              hover.position == BookmarkDropPosition.into;
          final isInvalidHighlight = isHoveredTarget && !hover.valid;
          final showBeforeLine =
              isHoveredTarget &&
              hover.valid &&
              (hover.position == BookmarkDropPosition.before ||
                  hover.position == BookmarkDropPosition.rootBefore);
          final showAfterLine =
              isHoveredTarget &&
              hover.valid &&
              (hover.position == BookmarkDropPosition.after ||
                  hover.position == BookmarkDropPosition.rootAfter);

          final rowColor = isInvalidHighlight
              ? scheme.error.withValues(alpha: 0.12)
              : isNestHighlight
              ? scheme.primary.withValues(alpha: 0.22)
              : isSelected && _selectedIds.length > 1
              ? scheme.primary.withValues(alpha: 0.14)
              : current
              ? scheme.primary.withValues(alpha: 0.16)
              : Colors.transparent;

          final borderColor = isInvalidHighlight
              ? scheme.error.withValues(alpha: 0.55)
              : isNestHighlight
              ? scheme.primary
              : atCursor
              ? scheme.primary
              : current || (isSelected && _selectedIds.length > 1)
              ? scheme.primary.withValues(alpha: 0.35)
              : null;

          return AnimatedOpacity(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 120),
            opacity: isDraggingSelf
                ? 0.35
                : isCut
                ? 0.52
                : 1.0,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Semantics(
                  button: true,
                  selected: current || isSelected,
                  label: tr(
                    hasChildren
                        ? '${node.title}, ${node.children.length} nested bookmarks'
                        : node.title,
                  ),
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onSecondaryTapDown: (details) => _showContextMenuAt(
                      context,
                      details.globalPosition,
                      row,
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () => _handleRowTap(row),
                        borderRadius: BorderRadius.circular(12),
                        hoverColor: colors.hover,
                        focusColor: scheme.primary.withValues(alpha: .16),
                        child: Container(
                          constraints: BoxConstraints(
                            minHeight: scale.minRowHeight,
                          ),
                          padding: EdgeInsets.only(left: 4 + indent, right: 2),
                          decoration: BoxDecoration(
                            color: rowColor,
                            borderRadius: BorderRadius.circular(12),
                            border: borderColor != null
                                ? Border.all(
                                    color: borderColor,
                                    width: isNestHighlight ? 1.6 : 0.9,
                                  )
                                : null,
                          ),
                          child: Row(
                            children: [
                              if (canDrag)
                                MouseRegion(
                                  cursor: _isDragging
                                      ? SystemMouseCursors.grabbing
                                      : SystemMouseCursors.grab,
                                  child: Listener(
                                    behavior: HitTestBehavior.opaque,
                                    onPointerDown: (e) => _onRowPointerDown(
                                      e,
                                      row,
                                      fromHandle: true,
                                    ),
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: _isTouchPlatform ? 4 : 2,
                                        vertical: 6,
                                      ),
                                      child: Icon(
                                        Icons.drag_indicator,
                                        size: _isTouchPlatform ? 18 : 15,
                                        color: scheme.onSurfaceVariant
                                            .withValues(alpha: 0.7),
                                      ),
                                    ),
                                  ),
                                )
                              else
                                const SizedBox(width: 2),
                              SizedBox(
                                width: 26,
                                child: hasChildren && row.trail == null
                                    ? IconButton(
                                        tooltip: tr(
                                          row.expanded
                                              ? 'Collapse section'
                                              : 'Expand section',
                                        ),
                                        onPressed: () => _toggleBranch(
                                          node.id,
                                          row.expanded,
                                        ),
                                        padding: EdgeInsets.zero,
                                        constraints:
                                            const BoxConstraints.tightFor(
                                              width: 26,
                                              height: 26,
                                            ),
                                        iconSize: 18,
                                        icon: Icon(
                                          row.expanded
                                              ? Icons.keyboard_arrow_down
                                              : Icons.keyboard_arrow_right,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      )
                                    : null,
                              ),
                              Expanded(
                                child: Listener(
                                  behavior: HitTestBehavior.translucent,
                                  onPointerDown: canDrag
                                      ? (e) => _onRowPointerDown(
                                          e,
                                          row,
                                          fromHandle: false,
                                        )
                                      : null,
                                  child: Row(
                                    children: [
                                      if (_touchSelectionMode)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 6,
                                          ),
                                          child: Icon(
                                            isSelected
                                                ? Icons.check_circle
                                                : Icons.radio_button_unchecked,
                                            size: 17,
                                            color: isSelected
                                                ? scheme.primary
                                                : scheme.onSurfaceVariant,
                                          ),
                                        )
                                      else
                                        Icon(
                                          current || node.color != null
                                              ? Icons.bookmark
                                              : Icons.bookmark_outline,
                                          size: 15,
                                          color: switch (node.color) {
                                            final color? => Color(
                                              0xFF000000 | color,
                                            ),
                                            _ when current => scheme.primary,
                                            _ => scheme.onSurfaceVariant,
                                          },
                                        ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 7,
                                          ),
                                          child: _rowTitle(
                                            row,
                                            scheme,
                                            TextStyle(
                                              fontSize: scale.fontSize,
                                              height: scale.lineHeight,
                                              fontWeight: current
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: destPage == null
                                                  ? scheme.onSurfaceVariant
                                                  : scheme.onSurface,
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (isNestHighlight)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 4,
                                          ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: scheme.primary,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons
                                                      .subdirectory_arrow_right,
                                                  size: 11,
                                                  color: scheme.onPrimary,
                                                ),
                                                const SizedBox(width: 2),
                                                Text(
                                                  'Nest',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: scheme.onPrimary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        )
                                      else if (isInvalidHighlight)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 6,
                                          ),
                                          child: Icon(
                                            Icons.block,
                                            size: 15,
                                            color: scheme.error,
                                          ),
                                        )
                                      else if (current)
                                        Container(
                                          margin: const EdgeInsets.only(
                                            right: 4,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: scheme.primary.withValues(
                                              alpha: .18,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Text(
                                            'Here',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: scheme.primary,
                                            ),
                                          ),
                                        )
                                      else if (destPage != null)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 4,
                                          ),
                                          child: Text(
                                            '$destPage',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: scheme.onSurfaceVariant,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              PopupMenuButton<String>(
                                tooltip: tr('Bookmark actions'),
                                enabled: !widget.busy,
                                padding: EdgeInsets.zero,
                                iconSize: 18,
                                onSelected: (action) =>
                                    unawaited(_handleMenuAction(action, row)),
                                itemBuilder: (_) =>
                                    _buildMenuItems(row, _cutIds),
                                icon: Icon(
                                  Icons.more_vert,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (showBeforeLine)
                  Positioned(
                    top: -4,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: _insertionLine(
                        context,
                        indent: indent,
                        isRootLevel:
                            hover.position == BookmarkDropPosition.rootBefore,
                      ),
                    ),
                  ),
                if (showAfterLine)
                  Positioned(
                    bottom: -4,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: _insertionLine(
                        context,
                        indent: indent,
                        isRootLevel:
                            hover.position == BookmarkDropPosition.rootAfter,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
