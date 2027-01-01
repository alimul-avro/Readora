import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:readora/library/library_panel.dart';
import 'package:readora/reader/reading_toolbar.dart';
import 'package:readora/reader/view_mode.dart';
import 'package:readora/ui/brand.dart';
import 'package:readora/ui/brand_logo.dart';
import 'package:readora/ui/liquid_glass.dart';
import 'package:readora/workspace/workspace_layout.dart';

Widget host(Widget child, {bool dark = false}) => MaterialApp(
  theme: Brand.light(),
  darkTheme: Brand.dark(),
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  home: Scaffold(body: child),
);

void main() {
  testWidgets('library shows an empty state and opens the picker', (
    tester,
  ) async {
    var opened = false;
    await tester.pumpWidget(
      host(
        LibraryPanel(
          documents: const [],
          onOpen: (_) async {},
          onTogglePin: (_) async {},
          onRemove: (_) async {},
          onRelink: (_) async {},
          onOpenPicker: () => opened = true,
        ),
      ),
    );
    expect(find.text('Library'), findsOneWidget);
    expect(find.textContaining('No recent documents yet'), findsOneWidget);
    await tester.tap(find.byTooltip('Open a PDF or a book'));
    expect(opened, isTrue);
  });

  testWidgets(
    'missing documents are labelled and pinned documents sort first',
    (tester) async {
      await tester.pumpWidget(
        host(
          LibraryPanel(
            documents: const [
              {
                'id': 'file:///one.pdf',
                'name': 'One',
                'last_opened': 200,
                'pinned': 0,
                'page': 3,
                'missing': 1,
              },
              {
                'id': 'file:///two.pdf',
                'name': 'Two',
                'last_opened': 100,
                'pinned': 1,
                'page': 9,
                'missing': 0,
              },
            ],
            onOpen: (_) async {},
            onTogglePin: (_) async {},
            onRemove: (_) async {},
            onRelink: (_) async {},
            onOpenPicker: () {},
          ),
        ),
      );
      expect(find.textContaining('File missing'), findsOneWidget);
      final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
      expect((tiles.first.title as Text).data, 'Two');
    },
  );

  testWidgets(
    'Liquid Glass toolbar supports horizontal/vertical docking, theme toggle, and bubble collapse',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var themeToggled = false;
      var collapsedToBubble = false;

      Widget buildBar(ToolbarDock dock, bool dark) => host(
        GlassScope(
          mode: GlassMode.blur,
          child: Center(
            child: UnifiedReadingToolbar(
              wide: true,
              dock: dock,
              documentName: 'Guide.pdf',
              page: 5,
              pageCount: 100,
              zoomPercent: ValueNotifier<int>(125),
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
              glassMode: GlassMode.blur,
              isDarkTheme: dark,
              toolbarAutoHideEnabled: false,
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
              onToggleTheme: () => themeToggled = true,
              onToggleGlass: () {},
              onOpenToolbarAutoHideSettings: () {},
              onOpenBookmarkAutoHideSettings: () {},
              onSetToolbarDock: (_) {},
              onCollapseToBubble: () => collapsedToBubble = true,
              onHideToolbar: () {},
              onDragStart: () {},
              onDragUpdate: (_) {},
              onDragEnd: () {},
              onShowAbout: () {},
              onCloseDocument: () {},
            ),
          ),
        ),
        dark: dark,
      );

      await tester.pumpWidget(buildBar(ToolbarDock.top, false));
      expect(find.text('5 / 100'), findsOneWidget);
      expect(find.text('125%'), findsOneWidget);
      await tester.tap(find.byTooltip('Switch to Dark Mode'));
      expect(themeToggled, isTrue);
      await tester.tap(find.byTooltip('Collapse toolbar to floating bubble'));
      expect(collapsedToBubble, isTrue);

      // Vertical left dock in dark mode renders without overflow
      await tester.pumpWidget(buildBar(ToolbarDock.left, true));
      expect(find.text('5'), findsOneWidget);
      expect(find.byTooltip('Switch to Light Mode'), findsOneWidget);
    },
  );

  testWidgets(
    'Concept A Lumina Fold wordmark and GlassBubble render in light & dark',
    (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        host(
          Column(
            children: [
              const ReadoraWordmark(showSubtitle: true),
              GlassBubble(
                icon: Icons.bookmarks_outlined,
                tooltip: 'Open bookmarks',
                showIndicatorDot: true,
                onTap: () => tapped = true,
              ),
            ],
          ),
          dark: true,
        ),
      );
      expect(find.text('Readora'), findsOneWidget);
      await tester.tap(find.byTooltip('Open bookmarks'));
      expect(tapped, isTrue);
    },
  );
}
