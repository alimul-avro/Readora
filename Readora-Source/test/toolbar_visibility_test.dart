import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:readora/reader/reading_toolbar.dart';
import 'package:readora/reader/toolbar_visibility.dart';
import 'package:readora/reader/view_mode.dart';
import 'package:readora/ui/liquid_glass.dart';
import 'package:readora/workspace/workspace_layout.dart';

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

    test('keeps toolbar pinned while menu or dialog is open even across independent pins', () async {
      final ctrl = ToolbarVisibilityController(
        isAndroidOverride: false,
        autoHideEnabled: true,
        autoHideDelay: const Duration(milliseconds: 1000),
      );
      ctrl.onDocumentOpened();
      expect(ctrl.visible, isTrue);

      // Open overflow popup menu (mouse exits bar toward overlay menu)
      ctrl.setMenuOpen(true);
      ctrl.onToolbarMouseExit();
      await Future<void>.delayed(const Duration(milliseconds: 1150));
      expect(ctrl.visible, isTrue);

      // Closing menu restarts countdown unless another pin (e.g. dialog) holds it
      ctrl.setDialogOpen(true);
      ctrl.setMenuOpen(false);
      await Future<void>.delayed(const Duration(milliseconds: 1150));
      expect(ctrl.visible, isTrue);

      ctrl.setDialogOpen(false);
      await Future<void>.delayed(const Duration(milliseconds: 1150));
      expect(ctrl.visible, isFalse);

      // Opening settings dialog reveals hidden toolbar immediately
      ctrl.setDialogOpen(true);
      expect(ctrl.visible, isTrue);
      ctrl.dispose();
    });

    test('onEdgeHoverEnter reveals hidden toolbar on desktop', () async {
      final ctrl = ToolbarVisibilityController(
        isAndroidOverride: false,
        autoHideEnabled: true,
        autoHideDelay: const Duration(milliseconds: 1000),
      );
      ctrl.onDocumentOpened();
      await Future<void>.delayed(const Duration(milliseconds: 1150));
      expect(ctrl.visible, isFalse);

      ctrl.onEdgeHoverEnter();
      expect(ctrl.visible, isTrue);
      ctrl.dispose();
    });
  });

  group('Toolbar UI accessibility & auto-hide escape hatch', () {
    testWidgets(
      'TopToolbarRevealTarget opens quick menu to turn off auto-hide or open settings',
      (tester) async {
        var disabledCount = 0;
        var settingsCount = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: TopToolbarRevealTarget(
                  autoHideEnabled: true,
                  onTap: () {},
                  onDisableAutoHide: () => disabledCount++,
                  onOpenSettings: () => settingsCount++,
                ),
              ),
            ),
          ),
        );

        await tester.longPress(find.byType(TopToolbarRevealTarget));
        await tester.pumpAndSettle();

        expect(find.text('Turn off toolbar auto-hide'), findsOneWidget);
        expect(find.text('Open settings…'), findsOneWidget);

        await tester.tap(find.text('Turn off toolbar auto-hide'));
        await tester.pumpAndSettle();
        expect(disabledCount, 1);

        await tester.longPress(find.byType(TopToolbarRevealTarget));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open settings…'));
        await tester.pumpAndSettle();
        expect(settingsCount, 1);
      },
    );

    testWidgets(
      'UnifiedReadingToolbar exposes direct settings button and tracks menu open/close',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var settingsOpened = 0;
        var menuOpenCalls = 0;
        var menuCloseCalls = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GlassScope(
                mode: GlassMode.solid,
                child: Center(
                  child: UnifiedReadingToolbar(
                    wide: true,
                    dock: ToolbarDock.top,
                    documentName: 'Guide.pdf',
                    page: 1,
                    pageCount: 10,
                    zoomPercent: ValueNotifier<int>(100),
                    canGoBack: false,
                    canGoForward: false,
                    hasStagedBookmarkEdits: false,
                    currentPageBookmarked: false,
                    panelVisible: false,
                    searchVisible: false,
                    markupActive: false,
                    hasMarkupShapes: false,
                    immersive: false,
                    busy: false,
                    viewMode: ReaderViewMode.fitWidth,
                    singlePage: false,
                    rotationQuarterTurns: 0,
                    glassMode: GlassMode.solid,
                    isDarkTheme: false,
                    toolbarAutoHideEnabled: true,
                    bookmarkAutoHideEnabled: false,
                    onBack: () {},
                    onForward: () {},
                    onPreviousPage: () {},
                    onNextPage: () {},
                    onJumpToPage: () {},
                    onZoomOut: () {},
                    onZoomIn: () {},
                    onResetZoom: () {},
                    onSetViewMode: (_) {},
                    onToggleSinglePage: () {},
                    onRotateCw: () {},
                    onRotateCcw: () {},
                    onResetRotation: () {},
                    onToggleBookmarkCurrentPage: () {},
                    onToggleBookmarkPanel: () {},
                    onToggleSearch: () {},
                    onToggleMarkup: () {},
                    onExportMarkupPdf: () {},
                    onSaveAction: (_) {},
                    onToggleImmersive: () {},
                    onToggleTheme: () {},
                    onToggleGlass: () {},
                    onOpenToolbarAutoHideSettings: () {},
                    onOpenBookmarkAutoHideSettings: () {},
                    onSetToolbarDock: (_) {},
                    onCollapseToBubble: () {},
                    onHideToolbar: () {},
                    onDragStart: () {},
                    onDragUpdate: (_) {},
                    onDragEnd: () {},
                    onOpenSettings: () => settingsOpened++,
                    onMenuOpened: () => menuOpenCalls++,
                    onMenuClosed: () => menuCloseCalls++,
                    onShowAbout: () {},
                    onCloseDocument: () {},
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byIcon(Icons.settings_outlined));
        await tester.pumpAndSettle();
        expect(settingsOpened, 1);

        await tester.tap(find.byIcon(Icons.more_horiz));
        await tester.pumpAndSettle();
        expect(menuOpenCalls, 1);

        await tester.tap(find.text('Actual size').last);
        await tester.pumpAndSettle();
        expect(menuCloseCalls, 1);
      },
    );
  });
}
