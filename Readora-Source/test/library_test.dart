import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:readora/core/preferences.dart';
import 'package:readora/library/library_panel.dart';
import 'package:readora/reader/all_tools.dart';
import 'package:readora/reader/reading_toolbar.dart';
import 'package:readora/storage/reader_database.dart';

Map<String, Object?> _row(String name, {int page = 1, int pages = 10}) => {
  'id': 'file:///C:/Books/$name.pdf',
  'name': name,
  'last_opened': pages,
  'pinned': 0,
  'page': page,
  'page_count': pages,
  'size': 1024 * pages,
  'missing': 0,
};

void main() {
  test('a removed entry comes back with its place', () async {
    final database = ReaderDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await database.ensureDocument('file:///a.pdf', 'a');
    await database.setSetting('view:file:///a.pdf', 'x');
    final kept = await database.takeOut('file:///a.pdf');
    expect(await database.recentDocuments(), isEmpty);
    expect(await database.setting('view:file:///a.pdf'), isNull);
    await database.putBack(kept);
    expect((await database.recentDocuments()).single['name'], 'a');
    expect(await database.setting('view:file:///a.pdf'), 'x');
  });

  test('a backup goes to another device without the lock', () async {
    final one = ReaderDatabase(NativeDatabase.memory());
    final two = ReaderDatabase(NativeDatabase.memory());
    addTearDown(one.close);
    addTearDown(two.close);
    await one.ensureDocument('file:///a.pdf', 'a');
    await one.setSetting('theme', 'dark');
    await one.setSetting('app_lock', 'secret');
    final text = await one.backup();
    expect(text, isNot(contains('secret')));
    await two.setSetting('app_lock', 'own');
    expect(await two.restoreBackup(text), 1);
    expect(await two.setting('theme'), 'dark');
    expect(await two.setting('app_lock'), 'own');
    // The same again is not newer.
    expect(await two.restoreBackup(text), 0);
    await expectLater(two.restoreBackup('{}'), throwsFormatException);
  });

  testWidgets('sorts by progress and removes several', (tester) async {
    addTearDown(() => Preferences.instance.librarySort = 'recent');
    List<String>? removed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LibraryPanel(
            documents: [
              _row('One', page: 1),
              _row('Two', page: 9),
              _row('Three', page: 5),
            ],
            onOpen: (_) async {},
            onTogglePin: (_) async {},
            onRemove: (_) async {},
            onRelink: (_) async {},
            onOpenPicker: () {},
            onRemoveAll: (ids) async => removed = ids,
            onPinAll: (_, _) async {},
          ),
        ),
      ),
    );
    Preferences.instance.librarySort = 'progress';
    await tester.pump();
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile));
    expect(
      [for (final tile in tiles) (tile.title! as Text).data],
      ['Two', 'Three', 'One'],
    );
    await tester.longPress(find.text('Two'));
    await tester.pump();
    await tester.tap(find.text('One'));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove from library'));
    await tester.pump();
    expect(removed, hasLength(2));
  });

  test('tools are found by any of their words', () {
    final tools = [
      const ReaderMenuAction.heading('This PDF'),
      ReaderMenuAction('Print…', () {}),
      ReaderMenuAction('Split…', () {}),
    ];
    expect(findTools(tools, ''), tools);
    expect(findTools(tools, 'pri').single.label, 'Print…');
    expect(findTools(tools, 'pdf split').single.label, 'Split…');
    expect(findTools(tools, 'zebra'), isEmpty);
  });
}
