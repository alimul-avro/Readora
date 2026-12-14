import 'package:flutter_test/flutter_test.dart';
import 'package:readora/workspace/workspace_layout.dart';

void main() {
  test('round-trips dock, size, floating position, bubbles, toolbar, and font scale', () {
    const original = WorkspaceLayout(
      dock: PanelDock.floating,
      width: 420,
      floatingX: 88,
      floatingY: 140,
      floatingWidth: 500,
      floatingHeight: 540,
      bookmarkFontScale: BookmarkFontScale.xl,
      bookmarkBubbleX: 18,
      bookmarkBubbleY: 310,
      bookmarkScrollOffset: 124.5,
      toolbarDock: ToolbarDock.right,
      toolbarFloatingX: 210,
      toolbarFloatingY: 44,
      toolbarCollapsedToBubble: true,
      toolbarBubbleX: 980,
      toolbarBubbleY: 36,
    );
    final restored = WorkspaceLayout.decode(original.encode());
    expect(restored.dock, PanelDock.floating);
    expect(restored.width, 420);
    expect(restored.floatingX, 88);
    expect(restored.floatingY, 140);
    expect(restored.floatingWidth, 500);
    expect(restored.floatingHeight, 540);
    expect(restored.bookmarkFontScale, BookmarkFontScale.xl);
    expect(restored.bookmarkBubbleX, 18);
    expect(restored.bookmarkBubbleY, 310);
    expect(restored.bookmarkScrollOffset, 124.5);
    expect(restored.toolbarDock, ToolbarDock.right);
    expect(restored.toolbarFloatingX, 210);
    expect(restored.toolbarFloatingY, 44);
    expect(restored.toolbarCollapsedToBubble, isTrue);
    expect(restored.toolbarBubbleX, 980);
    expect(restored.toolbarBubbleY, 36);
  });

  test('clamps invalid sizes and falls back for corrupt data', () {
    expect(const WorkspaceLayout().copyWith(width: 10).width, 220);
    expect(const WorkspaceLayout().copyWith(width: 9999).width, 620);
    expect(
      const WorkspaceLayout().copyWith(floatingHeight: 10).floatingHeight,
      WorkspaceBreakpoints.minFloatingHeight,
    );
    expect(WorkspaceLayout.decode('not json').dock, PanelDock.left);
    expect(WorkspaceLayout.decode(null).dock, PanelDock.left);
  });

  test('uses one breakpoint and never squeezes the page', () {
    expect(WorkspaceBreakpoints.isWide(699), isFalse);
    expect(WorkspaceBreakpoints.isWide(700), isTrue);
    const layout = WorkspaceLayout(width: 600);
    // A 900 px window leaves 320 px of page and 580 px for the dock.
    expect(WorkspaceBreakpoints.dockWidth(900, layout), 580);
    expect(
      WorkspaceBreakpoints.dockWidth(1200, layout),
      600,
      reason: 'wide windows keep the requested dock width',
    );
    // Narrower windows cap the dock so the page keeps 320 logical pixels.
    expect(WorkspaceBreakpoints.dockWidth(720, layout), 400);
    expect(WorkspaceBreakpoints.dockWidth(720, const WorkspaceLayout()), 290);
    // Very small windows fall back to the minimum dock width.
    expect(WorkspaceBreakpoints.dockWidth(300, layout), 220);
  });
}
