import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:readora/bookmarks/bookmark_move_engine.dart';
import 'package:readora/reader/bookmark_panel.dart';
import 'package:readora/ui/brand.dart';
import 'package:readora/ui/liquid_glass.dart';
import 'package:readora/workspace/workspace_layout.dart';

PdfOutlineNode _node(
  String title,
  int page, [
  List<PdfOutlineNode> children = const [],
]) => PdfOutlineNode(
  title: title,
  dest: PdfDest(page, PdfDestCommand.fit, const []),
  children: children,
);

Widget _wrapPanel({
  required List<PdfOutlineNode> outline,
  bool compact = false,
  bool dragAndDropEnabled = true,
  ValueChanged<bool>? onToggleDragAndDrop,
  BookmarkMoveCallback? onMoveBookmarks,
  BookmarkStructuralActionCallback? onStructuralAction,
  Future<void> Function(PdfOutlineNode, List<int>, String)? onNavigate,
  bool canUndoMove = false,
  bool canRedoMove = false,
  VoidCallback? onUndoMove,
  VoidCallback? onRedoMove,
  ValueChanged<String>? onInvalidMoveFeedback,
}) => MaterialApp(
  theme: Brand.light(),
  home: GlassScope(
    mode: GlassMode.solid,
    child: Scaffold(
      body: SizedBox(
        width: 340,
        height: 520,
        child: BookmarkPanel(
          outline: outline,
          currentPage: 1,
          pageCount: 10,
          busy: false,
          dirty: false,
          floating: true,
          compact: compact,
          width: 340,
          dock: PanelDock.floating,
          collapsed: false,
          fontScale: BookmarkFontScale.m,
          destinationOverrides: const <String, int>{},
          dragAndDropEnabled: dragAndDropEnabled,
          onToggleDragAndDrop: onToggleDragAndDrop,
          onMoveBookmarks: onMoveBookmarks,
          onStructuralAction: onStructuralAction,
          canUndoMove: canUndoMove,
          canRedoMove: canRedoMove,
          onUndoMove: onUndoMove,
          onRedoMove: onRedoMove,
          onInvalidMoveFeedback: onInvalidMoveFeedback,
          onNavigate: onNavigate ?? (_, _, _) async {},
          onCommand: (_, _, _, _) async {},
          onAdd: () async {},
          onClose: () async {},
          onDock: (_) async {},
          onToggleCollapse: () async {},
          onMove: (_) {},
          onMoveEnd: () {},
          onResizeEdge: (_, _) {},
          onResizeEnd: () {},
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'Windows mouse drag resolves exact per-row before, into, and after zones without ListView height distortion',
    (tester) async {
      String? navigatedTitle;
      final drops = <(List<String>, String, BookmarkDropPosition)>[];

      final outline = [
        _node('Chapter A', 1),
        _node('Chapter B', 2),
        _node('Chapter C', 3),
      ];

      await tester.pumpWidget(
        _wrapPanel(
          outline: outline,
          compact: false,
          onNavigate: (node, _, _) async => navigatedTitle = node.title,
          onMoveBookmarks: (sources, target, pos) async {
            drops.add((sources, target, pos));
          },
        ),
      );
      await tester.pumpAndSettle();

      // 1. Normal mouse click navigates cleanly without triggering drag
      await tester.tap(find.text('Chapter B'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(navigatedTitle, 'Chapter B');
      expect(drops, isEmpty);

      navigatedTitle = null;
      final cRect = tester.getRect(find.text('Chapter C'));
      final aRow = tester.getRect(
        find
            .ancestor(
              of: find.text('Chapter A'),
              matching: find.byType(InkWell),
            )
            .first,
      );

      // 2. Drag Chapter C to TOP edge of Chapter A -> Insert Before
      var gesture = await tester.startGesture(
        cRect.center,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await tester.pump();
      await gesture.moveTo(Offset(aRow.center.dx, aRow.top + 3));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(navigatedTitle, isNull);
      expect(drops.last.$1, ['Chapter C']);
      expect(drops.last.$2, 'Chapter A');
      expect(drops.last.$3, BookmarkDropPosition.before);

      // 3. Drag Chapter C to CENTER of Chapter A -> Nest Under Parent ('Nest' badge visible)
      gesture = await tester.startGesture(
        cRect.center,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await tester.pump();
      await gesture.moveTo(aRow.center);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Nest'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(drops.last.$2, 'Chapter A');
      expect(drops.last.$3, BookmarkDropPosition.into);

      // 4. Drag Chapter C to BOTTOM edge of Chapter A -> Insert After
      gesture = await tester.startGesture(
        cRect.center,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      );
      await tester.pump();
      await gesture.moveTo(Offset(aRow.center.dx, aRow.bottom - 3));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(drops.last.$2, 'Chapter A');
      expect(drops.last.$3, BookmarkDropPosition.after);
    },
  );

  testWidgets(
    'Android normal tap navigates; long-press initiates drag without navigating',
    (tester) async {
      String? navigatedTitle;
      List<String>? movedSources;
      String? movedTarget;

      final outline = [
        _node('Chapter A', 1),
        _node('Chapter B', 2),
        _node('Chapter C', 3),
      ];

      await tester.pumpWidget(
        _wrapPanel(
          outline: outline,
          compact: true,
          onNavigate: (node, _, _) async => navigatedTitle = node.title,
          onMoveBookmarks: (sources, target, pos) async {
            movedSources = sources;
            movedTarget = target;
          },
        ),
      );
      await tester.pumpAndSettle();

      // Normal tap navigates
      await tester.tap(find.text('Chapter B'));
      await tester.pumpAndSettle();
      expect(navigatedTitle, 'Chapter B');

      navigatedTitle = null;
      // Long-press drag Chapter C to Chapter A does NOT navigate to Chapter C
      final cCenter = tester.getCenter(find.text('Chapter C'));
      final aCenter = tester.getCenter(find.text('Chapter A'));
      final gesture = await tester.startGesture(
        cCenter,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.moveTo(aCenter);
      await tester.pump(const Duration(milliseconds: 60));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(navigatedTitle, isNull);
      expect(movedSources, ['Chapter C']);
      expect(movedTarget, 'Chapter A');
    },
  );

  testWidgets('rejects invalid drop onto own descendant and preserves tree', (
    tester,
  ) async {
    var moveCalled = false;
    String? feedback;

    final outline = [
      _node('Chapter A', 1, [_node('Section A1', 2)]),
      _node('Chapter B', 3),
    ];

    await tester.pumpWidget(
      _wrapPanel(
        outline: outline,
        compact: false,
        onMoveBookmarks: (_, _, _) async => moveCalled = true,
        onInvalidMoveFeedback: (msg) => feedback = msg,
      ),
    );
    await tester.pumpAndSettle();

    final parentCenter = tester.getCenter(find.text('Chapter A'));
    final childCenter = tester.getCenter(find.text('Section A1'));
    final gesture = await tester.startGesture(
      parentCenter,
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryMouseButton,
    );
    await tester.pump();
    await gesture.moveTo(childCenter);
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(moveCalled, isFalse);
    expect(feedback, isNotNull);
  });

  testWidgets(
    'context menu exposes structural actions and undo/redo buttons work',
    (tester) async {
      String? structuralAction;
      String? structuralId;
      var undoCount = 0;
      var redoCount = 0;

      final outline = [_node('Chapter A', 1), _node('Chapter B', 2)];

      await tester.pumpWidget(
        _wrapPanel(
          outline: outline,
          compact: false,
          canUndoMove: true,
          canRedoMove: true,
          onUndoMove: () => undoCount++,
          onRedoMove: () => redoCount++,
          onMoveBookmarks: (_, _, _) async {},
          onStructuralAction: (action, id) async {
            structuralAction = action;
            structuralId = id;
          },
        ),
      );
      await tester.pumpAndSettle();

      // Header undo & redo buttons
      await tester.tap(find.byTooltip('Undo bookmark move (Ctrl+Z)'));
      await tester.tap(find.byTooltip('Redo bookmark move (Ctrl+Y)'));
      await tester.pumpAndSettle();
      expect(undoCount, 1);
      expect(redoCount, 1);

      // Open context menu on Chapter B (2nd popup button) -> Nest under previous
      await tester.tap(find.byIcon(Icons.more_vert).at(1));
      await tester.pumpAndSettle();
      expect(find.text('Nest under previous'), findsOneWidget);
      await tester.tap(find.text('Nest under previous'));
      await tester.pumpAndSettle();

      expect(structuralAction, 'indent');
      expect(structuralId, 'Chapter B');
    },
  );

  testWidgets(
    'drag-and-drop toggle button enables and disables bookmark dragging on Android',
    (tester) async {
      var dndEnabled = false;
      var moveCalled = false;
      String? navigatedTitle;

      final outline = [_node('Chapter A', 1), _node('Chapter B', 2)];

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => _wrapPanel(
            outline: outline,
            compact: true,
            dragAndDropEnabled: dndEnabled,
            onToggleDragAndDrop: (next) => setState(() => dndEnabled = next),
            onNavigate: (node, _, _) async => navigatedTitle = node.title,
            onMoveBookmarks: (_, _, _) async => moveCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially OFF: toggle tooltip says 'Enable bookmark drag & drop',
      // and only the panel header drag handle exists (no row drag handles).
      expect(find.byTooltip('Enable bookmark drag & drop'), findsOneWidget);
      expect(find.byIcon(Icons.drag_indicator), findsOneWidget);

      // Long-press drag while OFF does NOT move bookmarks
      final bCenter = tester.getCenter(find.text('Chapter B'));
      final aCenter = tester.getCenter(find.text('Chapter A'));
      var gesture = await tester.startGesture(
        bCenter,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.moveTo(aCenter);
      await tester.pump(const Duration(milliseconds: 60));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(moveCalled, isFalse);

      // Normal tap still navigates while OFF
      await tester.tap(find.text('Chapter B'));
      await tester.pumpAndSettle();
      expect(navigatedTitle, 'Chapter B');

      // Tap toggle button -> enables drag & drop and reveals row drag handles
      await tester.tap(find.byTooltip('Enable bookmark drag & drop'));
      await tester.pumpAndSettle();
      expect(dndEnabled, isTrue);
      expect(find.byTooltip('Disable bookmark drag & drop'), findsOneWidget);
      expect(find.byIcon(Icons.drag_indicator), findsNWidgets(3));

      // Long-press drag while ON commits move
      gesture = await tester.startGesture(
        bCenter,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump(const Duration(milliseconds: 400));
      await gesture.moveTo(aCenter);
      await tester.pump(const Duration(milliseconds: 60));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(moveCalled, isTrue);
    },
  );
}
