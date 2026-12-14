import 'dart:convert';
import 'dart:math' as math;

enum PanelDock { left, right, floating, hidden }

/// Docking or floating placement of the single primary reading toolbar.
enum ToolbarDock {
  top,
  bottom,
  left,
  right,
  floating;

  bool get isVertical => this == left || this == right;
  bool get isHorizontal => !isVertical;

  static ToolbarDock fromName(String? value) => ToolbarDock.values.firstWhere(
    (d) => d.name == value,
    orElse: () => ToolbarDock.top,
  );
}

/// Layout-safe bookmark panel typography scale (5 bounded steps).
enum BookmarkFontScale {
  xs(
    label: 'XS',
    fontSize: 11.5,
    lineHeight: 1.25,
    minRowHeight: 38,
    indent: 14,
  ),
  s(label: 'S', fontSize: 12.5, lineHeight: 1.25, minRowHeight: 40, indent: 15),
  m(label: 'M', fontSize: 13.5, lineHeight: 1.30, minRowHeight: 44, indent: 16),
  l(label: 'L', fontSize: 15.0, lineHeight: 1.35, minRowHeight: 48, indent: 18),
  xl(
    label: 'XL',
    fontSize: 17.0,
    lineHeight: 1.35,
    minRowHeight: 52,
    indent: 18,
  );

  const BookmarkFontScale({
    required this.label,
    required this.fontSize,
    required this.lineHeight,
    required this.minRowHeight,
    required this.indent,
  });

  final String label;
  final double fontSize;
  final double lineHeight;
  final double minRowHeight;
  final double indent;

  bool get canDecrease => index > 0;
  bool get canIncrease => index < BookmarkFontScale.values.length - 1;

  BookmarkFontScale get smaller =>
      canDecrease ? BookmarkFontScale.values[index - 1] : this;
  BookmarkFontScale get larger =>
      canIncrease ? BookmarkFontScale.values[index + 1] : this;

  /// Caps indentation so deeply nested bookmarks never crush title text even
  /// at XL font scale.
  double indentForDepth(int depth, double panelWidth) {
    final maxIndent = math.max(24.0, panelWidth * 0.34);
    return (depth * indent).clamp(0.0, maxIndent);
  }

  static BookmarkFontScale fromName(String? value) => BookmarkFontScale.values
      .firstWhere((s) => s.name == value, orElse: () => BookmarkFontScale.m);
}

/// Shared responsive thresholds. Keep UI and tests on the same values.
abstract final class WorkspaceBreakpoints {
  static const double wide = 700;
  static const double rail = 56;
  static const double minDock = 220;
  static const double maxDock = 620;
  static const double minFloatingWidth = 240;
  static const double maxFloatingWidth = 720;
  static const double minFloatingHeight = 200;
  static const double maxFloatingHeight = 2000;

  static bool isWide(double width) => width >= wide;

  /// A docked outline may not squeeze the page below 320 logical pixels.
  static double dockWidth(double viewportWidth, WorkspaceLayout layout) {
    final ceiling = (viewportWidth - 320).clamp(minDock, maxDock);
    return layout.width.clamp(minDock, ceiling);
  }
}

/// Pure geometry helpers for edge-snapping floating bubbles and toolbar docking.
abstract final class FloatingGeometry {
  /// Gently snaps a bubble coordinate to the nearest horizontal screen edge
  /// (left or right) while clamping strictly inside safe margins.
  static ({double x, double y}) snapBubbleToEdge({
    required double x,
    required double y,
    required double viewportWidth,
    required double viewportHeight,
    required double bubbleSize,
    double margin = 12,
    double safeTop = 0,
    double safeBottom = 0,
  }) {
    final minX = margin;
    final maxX = math.max(minX, viewportWidth - bubbleSize - margin);
    final minY = safeTop + margin;
    final maxY = math.max(
      minY,
      viewportHeight - safeBottom - bubbleSize - margin,
    );
    final centerX = x + bubbleSize / 2;
    final snappedX = centerX < viewportWidth / 2 ? minX : maxX;
    return (x: snappedX, y: y.clamp(minY, maxY).toDouble());
  }

  /// Clamps a bubble coordinate inside the visible viewport without snapping.
  static ({double x, double y}) clampBubble({
    required double x,
    required double y,
    required double viewportWidth,
    required double viewportHeight,
    required double bubbleSize,
    double margin = 12,
    double safeTop = 0,
    double safeBottom = 0,
  }) {
    final minX = margin;
    final maxX = math.max(minX, viewportWidth - bubbleSize - margin);
    final minY = safeTop + margin;
    final maxY = math.max(
      minY,
      viewportHeight - safeBottom - bubbleSize - margin,
    );
    return (
      x: x.clamp(minX, maxX).toDouble(),
      y: y.clamp(minY, maxY).toDouble(),
    );
  }

  /// Adjusts [secondary] along the vertical axis if it overlaps [primary]
  /// (pure visual collision avoidance; never mutates saved preferences).
  static ({double x, double y}) avoidBubbleOverlap({
    required ({double x, double y}) primary,
    required ({double x, double y}) secondary,
    required double viewportHeight,
    required double bubbleSize,
    double gap = 12,
    double margin = 12,
    double safeTop = 0,
    double safeBottom = 0,
  }) {
    final dx = secondary.x - primary.x;
    final dy = secondary.y - primary.y;
    final minDist = bubbleSize + gap;
    if (dx * dx + dy * dy >= minDist * minDist) return secondary;

    final minY = safeTop + margin;
    final maxY = math.max(
      minY,
      viewportHeight - safeBottom - bubbleSize - margin,
    );
    final below = primary.y + minDist;
    if (below <= maxY) {
      return (x: secondary.x, y: below);
    }
    final above = primary.y - minDist;
    if (above >= minY) {
      return (x: secondary.x, y: above);
    }
    return secondary;
  }

  /// Detects if a dragged toolbar release point is within [threshold] of a
  /// viewport edge, returning the matching [ToolbarDock] edge or `null` if
  /// released in the interior.
  static ToolbarDock? detectNearestEdge({
    required double centerX,
    required double centerY,
    required double viewportWidth,
    required double viewportHeight,
    double threshold = 58,
  }) {
    final dTop = centerY;
    final dBottom = viewportHeight - centerY;
    final dLeft = centerX;
    final dRight = viewportWidth - centerX;
    final minD = math.min(math.min(dTop, dBottom), math.min(dLeft, dRight));
    if (minD > threshold) return null;
    if (minD == dTop) return ToolbarDock.top;
    if (minD == dBottom) return ToolbarDock.bottom;
    if (minD == dLeft) return ToolbarDock.left;
    return ToolbarDock.right;
  }
}

class WorkspaceLayout {
  const WorkspaceLayout({
    this.dock = PanelDock.left,
    this.width = 290,
    this.floatingX = 24,
    this.floatingY = 76,
    this.floatingWidth = 340,
    this.floatingHeight = 460,
    this.collapsed = false,
    this.bookmarkFontScale = BookmarkFontScale.m,
    this.bookmarkBubbleX = 12,
    this.bookmarkBubbleY = 220,
    this.bookmarkScrollOffset = 0,
    this.toolbarDock = ToolbarDock.top,
    this.toolbarFloatingX = 24,
    this.toolbarFloatingY = 16,
    this.toolbarCollapsedToBubble = false,
    this.toolbarBubbleX = 100000,
    this.toolbarBubbleY = 16,
  });

  // Bookmark panel & bubble state
  final PanelDock dock;
  final double width;
  final double floatingX;
  final double floatingY;
  final double floatingWidth;
  final double floatingHeight;
  final bool collapsed;
  final BookmarkFontScale bookmarkFontScale;
  final double bookmarkBubbleX;
  final double bookmarkBubbleY;
  final double bookmarkScrollOffset;

  // Toolbar & bubble state (completely independent of bookmark panel/bubble)
  final ToolbarDock toolbarDock;
  final double toolbarFloatingX;
  final double toolbarFloatingY;
  final bool toolbarCollapsedToBubble;
  final double toolbarBubbleX;
  final double toolbarBubbleY;

  bool get isBookmarkPanelOpen => dock != PanelDock.hidden;

  WorkspaceLayout copyWith({
    PanelDock? dock,
    double? width,
    double? floatingX,
    double? floatingY,
    double? floatingWidth,
    double? floatingHeight,
    bool? collapsed,
    BookmarkFontScale? bookmarkFontScale,
    double? bookmarkBubbleX,
    double? bookmarkBubbleY,
    double? bookmarkScrollOffset,
    ToolbarDock? toolbarDock,
    double? toolbarFloatingX,
    double? toolbarFloatingY,
    bool? toolbarCollapsedToBubble,
    double? toolbarBubbleX,
    double? toolbarBubbleY,
  }) => WorkspaceLayout(
    dock: dock ?? this.dock,
    width: (width ?? this.width).clamp(220, 620),
    floatingX: (floatingX ?? this.floatingX).clamp(0, 100000),
    floatingY: (floatingY ?? this.floatingY).clamp(0, 100000),
    floatingWidth: (floatingWidth ?? this.floatingWidth).clamp(
      WorkspaceBreakpoints.minFloatingWidth,
      WorkspaceBreakpoints.maxFloatingWidth,
    ),
    floatingHeight: (floatingHeight ?? this.floatingHeight).clamp(
      WorkspaceBreakpoints.minFloatingHeight,
      WorkspaceBreakpoints.maxFloatingHeight,
    ),
    collapsed: collapsed ?? this.collapsed,
    bookmarkFontScale: bookmarkFontScale ?? this.bookmarkFontScale,
    bookmarkBubbleX: (bookmarkBubbleX ?? this.bookmarkBubbleX).clamp(0, 100000),
    bookmarkBubbleY: (bookmarkBubbleY ?? this.bookmarkBubbleY).clamp(0, 100000),
    bookmarkScrollOffset: (bookmarkScrollOffset ?? this.bookmarkScrollOffset)
        .clamp(0, 1000000),
    toolbarDock: toolbarDock ?? this.toolbarDock,
    toolbarFloatingX: (toolbarFloatingX ?? this.toolbarFloatingX).clamp(
      0,
      100000,
    ),
    toolbarFloatingY: (toolbarFloatingY ?? this.toolbarFloatingY).clamp(
      0,
      100000,
    ),
    toolbarCollapsedToBubble:
        toolbarCollapsedToBubble ?? this.toolbarCollapsedToBubble,
    toolbarBubbleX: (toolbarBubbleX ?? this.toolbarBubbleX).clamp(0, 100000),
    toolbarBubbleY: (toolbarBubbleY ?? this.toolbarBubbleY).clamp(0, 100000),
  );

  String encode() => jsonEncode({
    'dock': dock.name,
    'width': width,
    'x': floatingX,
    'y': floatingY,
    'floatingWidth': floatingWidth,
    'floatingHeight': floatingHeight,
    'collapsed': collapsed,
    'bookmarkFontScale': bookmarkFontScale.name,
    'bookmarkBubbleX': bookmarkBubbleX,
    'bookmarkBubbleY': bookmarkBubbleY,
    'bookmarkScrollOffset': bookmarkScrollOffset,
    'toolbarDock': toolbarDock.name,
    'toolbarFloatingX': toolbarFloatingX,
    'toolbarFloatingY': toolbarFloatingY,
    'toolbarCollapsedToBubble': toolbarCollapsedToBubble,
    'toolbarBubbleX': toolbarBubbleX,
    'toolbarBubbleY': toolbarBubbleY,
  });

  factory WorkspaceLayout.decode(String? value) {
    if (value == null || value.isEmpty) return const WorkspaceLayout();
    try {
      final map = jsonDecode(value) as Map<String, dynamic>;
      return WorkspaceLayout(
        dock: PanelDock.values.firstWhere(
          (d) => d.name == map['dock'],
          orElse: () => PanelDock.left,
        ),
        width: ((map['width'] as num?)?.toDouble() ?? 290).clamp(220, 620),
        floatingX: ((map['x'] as num?)?.toDouble() ?? 24).clamp(0, 100000),
        floatingY: ((map['y'] as num?)?.toDouble() ?? 76).clamp(0, 100000),
        floatingWidth: ((map['floatingWidth'] as num?)?.toDouble() ?? 340)
            .clamp(
              WorkspaceBreakpoints.minFloatingWidth,
              WorkspaceBreakpoints.maxFloatingWidth,
            ),
        floatingHeight: ((map['floatingHeight'] as num?)?.toDouble() ?? 460)
            .clamp(
              WorkspaceBreakpoints.minFloatingHeight,
              WorkspaceBreakpoints.maxFloatingHeight,
            ),
        collapsed: map['collapsed'] == true,
        bookmarkFontScale: BookmarkFontScale.fromName(
          map['bookmarkFontScale'] as String?,
        ),
        bookmarkBubbleX: ((map['bookmarkBubbleX'] as num?)?.toDouble() ?? 12)
            .clamp(0, 100000),
        bookmarkBubbleY: ((map['bookmarkBubbleY'] as num?)?.toDouble() ?? 220)
            .clamp(0, 100000),
        bookmarkScrollOffset:
            ((map['bookmarkScrollOffset'] as num?)?.toDouble() ?? 0).clamp(
              0,
              1000000,
            ),
        toolbarDock: ToolbarDock.fromName(map['toolbarDock'] as String?),
        toolbarFloatingX: ((map['toolbarFloatingX'] as num?)?.toDouble() ?? 24)
            .clamp(0, 100000),
        toolbarFloatingY: ((map['toolbarFloatingY'] as num?)?.toDouble() ?? 16)
            .clamp(0, 100000),
        toolbarCollapsedToBubble: map['toolbarCollapsedToBubble'] == true,
        toolbarBubbleX: ((map['toolbarBubbleX'] as num?)?.toDouble() ?? 100000)
            .clamp(0, 100000),
        toolbarBubbleY: ((map['toolbarBubbleY'] as num?)?.toDouble() ?? 16)
            .clamp(0, 100000),
      );
    } catch (_) {
      return const WorkspaceLayout();
    }
  }
}
