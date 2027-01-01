import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:readora/reader/reader_shortcuts.dart';
import 'package:readora/ui/bangla.dart';
import 'package:readora/ui/language.dart';

void main() {
  tearDown(() => Language.choose('en'));

  test('texts with parts that change', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(tr('Page 3 of 12'), 'Page 3 of 12');
    Language.choose('bn');
    expect(tr('Page 3 of 12'), 'পৃষ্ঠা 3 / 12');
    expect(tr('Opened "a (1).pdf".'), '"a (1).pdf" খোলা হয়েছে।');
    expect(tr('3 bookmarks added.'), '3টি বুকমার্ক যোগ হয়েছে।');
    expect(tr('1 bookmark added.'), '1টি বুকমার্ক যোগ হয়েছে।');
    expect(tr('Remove Highlight'), 'হাইলাইট সরান');
    expect(tr('Something new'), 'Something new');
    expect(tr<String?>(null), isNull);
  });

  test('every translation has all parts, and every tool has one', () {
    for (final MapEntry(:key, :value) in bangla.entries) {
      final parts = '{}'.allMatches(key).length;
      final shown = '{}'.allMatches(value).length;
      expect(shown, inInclusiveRange(parts == 0 ? 0 : 1, parts), reason: key);
    }
    final missing = [
      for (final action in ReaderShortcutAction.values)
        if (!bangla.containsKey(action.label)) action.label,
    ];
    expect(missing, isEmpty);
  });

  testWidgets('the screen changes its language at once', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Column(children: [Text('Settings'), Text.own('Settings')]),
      ),
    );
    expect(find.text('সেটিংস'), findsNothing);
    Language.choose('bn');
    await tester.pumpAndSettle();
    expect(find.text('সেটিংস'), findsOneWidget);
    Language.choose('en');
    await tester.pumpAndSettle();
    expect(find.text('সেটিংস'), findsNothing);
  });
}
