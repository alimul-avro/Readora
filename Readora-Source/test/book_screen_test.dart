import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:readora/book/book.dart';
import 'package:readora/book/book_notes.dart';
import 'package:readora/book/book_screen.dart';

void main() {
  Book book() => Book(
    title: 'Story',
    blocks: [
      for (var i = 0; i < 200; i++)
        i % 50 == 0
            ? Block(BlockKind.heading, text: 'Part ${i ~/ 50 + 1}', level: 1)
            : Block(
                BlockKind.text,
                text: 'Line $i of the story. ${i == 120 ? 'A zebra.' : ''}',
                runs: i == 1 ? const [Run(0, 4, 0, '#end')] : const [],
              ),
    ],
    contents: [
      for (var i = 0; i < 4; i++) ContentsEntry('Part ${i + 1}', 0, i * 50),
    ],
    anchors: const {'#end': 199},
  );

  Future<BookNotes> show(WidgetTester tester, {BookNotes? notes}) async {
    final own = notes ?? BookNotes();
    await tester.pumpWidget(
      MaterialApp(
        home: BookScreen(
          book: book(),
          name: 'story.epub',
          notes: own,
          onSave: (_, _) async {},
          onLink: (_) {},
          onSettings: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    return own;
  }

  testWidgets('opens at the last place, and keeps a new one', (tester) async {
    final notes = await show(tester, notes: BookNotes(block: 60));
    expect(find.textContaining('Line 60 '), findsOneWidget);
    expect(find.text('Part 2'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(notes.block, lessThan(60));
    final kept = BookNotes.decode(notes.encode(), 200);
    expect(kept.block, notes.block);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('finds text and goes through the contents', (tester) async {
    final notes = await show(tester);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ZÉBRA');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('1 / 1'), findsOneWidget);
    expect(notes.block, 120);
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Contents, bookmarks and highlights'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Part 2'));
    await tester.pumpAndSettle();
    expect(notes.block, 50);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('selected text becomes a highlight', (tester) async {
    final notes = await show(tester);
    final line = find.textContaining('Line 2 ');
    final at = tester.getTopLeft(line) + const Offset(4, 8);
    await tester.longPressAt(at);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Highlight'));
    await tester.pumpAndSettle();
    final mark = notes.marks.single;
    expect((mark.block, mark.start, mark.end), (2, 0, 4));
    await tester.tap(find.byTooltip('Add bookmark'));
    await tester.pumpAndSettle();
    expect(notes.places.single.title, 'Part 1');
    expect(BookNotes.decode(notes.encode(), 200).marks.single.end, 4);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });
}
