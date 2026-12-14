import 'package:flutter_test/flutter_test.dart';
import 'package:readora/reader/toolbar_visibility.dart';

void main() {
  group('ToolbarVisibilityController (Windows)', () {
    test(
      'auto-hides after delay, reveals on top-edge hover, and hides on exit',
      () async {
        final ctrl = ToolbarVisibilityController(
          isAndroidOverride: false,
          autoHideEnabled: true,
          autoHideDelay: const Duration(milliseconds: 1000),
        );
        ctrl.onDocumentOpened();
        expect(ctrl.visible, isTrue);

        await Future<void>.delayed(const Duration(milliseconds: 1150));
        expect(ctrl.visible, isFalse);

        // Mouse enters top edge -> reveals and stays visible while hovered
        ctrl.onTopEdgeMouseEnter();
        expect(ctrl.visible, isTrue);
        await Future<void>.delayed(const Duration(milliseconds: 1150));
        expect(ctrl.visible, isTrue);

        // Mouse exits -> hides again after delay
        ctrl.onToolbarMouseExit();
        await Future<void>.delayed(const Duration(milliseconds: 1150));
        expect(ctrl.visible, isFalse);
        ctrl.dispose();
      },
    );

    test(
      'stays visible when auto-hide is disabled until manually hidden',
      () async {
        final ctrl = ToolbarVisibilityController(
          isAndroidOverride: false,
          autoHideEnabled: false,
          autoHideDelay: const Duration(milliseconds: 1000),
        );
        ctrl.onDocumentOpened();
        await Future<void>.delayed(const Duration(milliseconds: 1150));
        expect(ctrl.visible, isTrue);

        ctrl.toggleManualVisibility();
        expect(ctrl.visible, isFalse);
        ctrl.toggleManualVisibility();
        expect(ctrl.visible, isTrue);
        ctrl.dispose();
      },
    );
  });

  group('ToolbarVisibilityController (Android)', () {
    test(
      'auto-hides after delay and only reveals via dedicated toggle target',
      () async {
        final ctrl = ToolbarVisibilityController(
          isAndroidOverride: true,
          autoHideEnabled: true,
          autoHideDelay: const Duration(milliseconds: 1000),
        );
        ctrl.onDocumentOpened();
        expect(ctrl.visible, isTrue);

        await Future<void>.delayed(const Duration(milliseconds: 1150));
        expect(ctrl.visible, isFalse);

        // Hover events are ignored on Android
        ctrl.onTopEdgeMouseEnter();
        expect(ctrl.visible, isFalse);

        // Dedicated top reveal target reveals the toolbar and resumes auto-hide
        ctrl.toggleManualVisibility();
        expect(ctrl.visible, isTrue);

        await Future<void>.delayed(const Duration(milliseconds: 1150));
        expect(ctrl.visible, isFalse);
        ctrl.dispose();
      },
    );

    test(
      'stays visible when disabled and supports manual tap toggle',
      () async {
        final ctrl = ToolbarVisibilityController(
          isAndroidOverride: true,
          autoHideEnabled: false,
          autoHideDelay: const Duration(milliseconds: 1000),
        );
        ctrl.onDocumentOpened();
        await Future<void>.delayed(const Duration(milliseconds: 1150));
        expect(ctrl.visible, isTrue);

        ctrl.toggleManualVisibility();
        expect(ctrl.visible, isFalse);
        ctrl.toggleManualVisibility();
        expect(ctrl.visible, isTrue);
        ctrl.dispose();
      },
    );
  });
}
