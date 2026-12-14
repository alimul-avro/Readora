import 'package:flutter_test/flutter_test.dart';
import 'package:readora/reader/reader_chrome_state.dart';
import 'package:readora/workspace/workspace_layout.dart';

void main() {
  group('BookmarkAutoHideController (independent from toolbar)', () {
    test('auto-collapses after configured delay and pauses on hover', () async {
      var collapsedCount = 0;
      final ctrl = BookmarkAutoHideController(
        autoHideEnabled: true,
        autoHideDelay: const Duration(milliseconds: 1500),
        onAutoHideTriggered: () => collapsedCount++,
      );
      ctrl.onPanelOpened();

      // Hover pauses countdown
      ctrl.onPointerEnter();
      await Future<void>.delayed(const Duration(milliseconds: 1650));
      expect(collapsedCount, 0);

      // Exit restarts countdown and triggers once
      ctrl.onPointerExit();
      await Future<void>.delayed(const Duration(milliseconds: 1650));
      expect(collapsedCount, 1);
      ctrl.dispose();
    });

    test('does not fire when disabled', () async {
      var collapsedCount = 0;
      final ctrl = BookmarkAutoHideController(
        autoHideEnabled: false,
        autoHideDelay: const Duration(milliseconds: 1500),
        onAutoHideTriggered: () => collapsedCount++,
      );
      ctrl.onPanelOpened();
      await Future<void>.delayed(const Duration(milliseconds: 1650));
      expect(collapsedCount, 0);
      ctrl.dispose();
    });
  });

  group('CleanReadingController (Android two-tap clean reading)', () {
    test(
      'first tap captures exact state and second tap restores it verbatim',
      () {
        final ctrl = CleanReadingController();
        expect(ctrl.active, isFalse);

        // Case 1: Toolbar in bubble mode, bookmark panel open, not immersive
        const snap1 = CleanReadingSnapshot(
          toolbarVisible: true,
          toolbarCollapsedToBubble: true,
          bookmarkPanelOpen: true,
          searchVisible: false,
          markupActive: false,
          wasImmersive: false,
        );
        expect(ctrl.enter(snap1), isTrue);
        expect(ctrl.active, isTrue);
        expect(ctrl.enter(snap1), isFalse); // idempotent while active

        final restored1 = ctrl.exit();
        expect(ctrl.active, isFalse);
        expect(restored1, isNotNull);
        expect(restored1!.toolbarVisible, isTrue);
        expect(restored1.toolbarCollapsedToBubble, isTrue);
        expect(restored1.bookmarkPanelOpen, isTrue);

        // Case 2: Toolbar was independently auto-hidden (toolbarVisible: false)
        // Second tap must restore it as hidden rather than forcing it open.
        const snap2 = CleanReadingSnapshot(
          toolbarVisible: false,
          toolbarCollapsedToBubble: false,
          bookmarkPanelOpen: false,
          searchVisible: false,
          markupActive: false,
          wasImmersive: false,
        );
        expect(ctrl.enter(snap2), isTrue);
        final restored2 = ctrl.exit();
        expect(restored2!.toolbarVisible, isFalse);
        expect(restored2.bookmarkPanelOpen, isFalse);
        ctrl.dispose();
      },
    );
  });

  group('FloatingGeometry (edge snap, bubble collision, toolbar docking)', () {
    test(
      'snaps bubbles gently to nearest horizontal edge inside safe area',
      () {
        final leftSnap = FloatingGeometry.snapBubbleToEdge(
          x: 100,
          y: 300,
          viewportWidth: 400,
          viewportHeight: 800,
          bubbleSize: 52,
          safeTop: 24,
          safeBottom: 16,
        );
        expect(leftSnap.x, 12);
        expect(leftSnap.y, 300);

        final rightSnap = FloatingGeometry.snapBubbleToEdge(
          x: 310,
          y: 9999,
          viewportWidth: 400,
          viewportHeight: 800,
          bubbleSize: 52,
          safeTop: 24,
          safeBottom: 16,
        );
        expect(rightSnap.x, 400 - 52 - 12);
        expect(rightSnap.y, 800 - 16 - 52 - 12);
      },
    );

    test(
      'avoids overlapping bubbles without mutating independent positions',
      () {
        const primary = (x: 12.0, y: 100.0);
        const secondary = (x: 14.0, y: 108.0);
        final adjusted = FloatingGeometry.avoidBubbleOverlap(
          primary: primary,
          secondary: secondary,
          viewportHeight: 800,
          bubbleSize: 48,
        );
        expect((adjusted.y - primary.y).abs(), greaterThanOrEqualTo(60));
      },
    );

    test('detects all four toolbar docking edges and floating interior', () {
      expect(
        FloatingGeometry.detectNearestEdge(
          centerX: 600,
          centerY: 20,
          viewportWidth: 1200,
          viewportHeight: 800,
        ),
        ToolbarDock.top,
      );
      expect(
        FloatingGeometry.detectNearestEdge(
          centerX: 600,
          centerY: 780,
          viewportWidth: 1200,
          viewportHeight: 800,
        ),
        ToolbarDock.bottom,
      );
      expect(
        FloatingGeometry.detectNearestEdge(
          centerX: 25,
          centerY: 400,
          viewportWidth: 1200,
          viewportHeight: 800,
        ),
        ToolbarDock.left,
      );
      expect(
        FloatingGeometry.detectNearestEdge(
          centerX: 1180,
          centerY: 400,
          viewportWidth: 1200,
          viewportHeight: 800,
        ),
        ToolbarDock.right,
      );
      expect(
        FloatingGeometry.detectNearestEdge(
          centerX: 600,
          centerY: 400,
          viewportWidth: 1200,
          viewportHeight: 800,
        ),
        isNull,
      );
    });
  });

  group('BookmarkFontScale', () {
    test('steps cleanly within bounds and caps deep nesting indentation', () {
      expect(BookmarkFontScale.xs.canDecrease, isFalse);
      expect(BookmarkFontScale.xl.canIncrease, isFalse);
      expect(BookmarkFontScale.m.larger, BookmarkFontScale.l);
      expect(BookmarkFontScale.m.smaller, BookmarkFontScale.s);
      // Even at depth 10 and XL font size on a 260px panel, indent stays <= 34%.
      expect(
        BookmarkFontScale.xl.indentForDepth(10, 260),
        lessThanOrEqualTo(260 * 0.34 + 0.01),
      );
    });
  });
}
