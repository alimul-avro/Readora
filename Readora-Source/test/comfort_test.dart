import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:readora/core/look.dart';
import 'package:readora/core/natural_order.dart';
import 'package:readora/core/preferences.dart';
import 'package:readora/core/services/update_widgets.dart';
import 'package:readora/platform/sounds.dart';
import 'package:readora/reader/comfort.dart';
import 'package:readora/reader/focus_reader.dart';
import 'package:readora/reader/look_settings.dart';
import 'package:readora/reader/page_look.dart';
import 'package:readora/reader/reader_gestures.dart';
import 'package:readora/reader/text_look.dart';

void main() {
  setUp(() => Preferences.instance.attach(null, (_, _) async {}));

  test('files of a book come in the order that people expect', () {
    final names = ['Chapter 10.pdf', 'chapter 2.pdf', 'Chapter 1.pdf'];
    expect(names..sort(naturalOrder), [
      'Chapter 1.pdf',
      'chapter 2.pdf',
      'Chapter 10.pdf',
    ]);
    expect(
      nameWithoutNumbers('Chapter 2.pdf'),
      nameWithoutNumbers('Chapter 10.pdf'),
    );
  });

  test('the start of words is bold, but not in scripts that join', () {
    expect(TextLook.boldStarts('the reading'), [
      1, 0, 0, 0, 1, 1, 1, 1, 0, 0, 0, //
    ]);
    expect(TextLook.boldStarts('বাংলা'), everyElement(0));
  });

  test('a picture is found, and text is not taken for one', () {
    const width = 120, height = 160;
    final pixels = Uint8List(width * height * 4)
      ..fillRange(0, width * height * 4, 255);
    void box(int left, int top, int right, int bottom) {
      for (var y = top; y < bottom; y++) {
        pixels.fillRange((y * width + left) * 4, (y * width + right) * 4, 90);
      }
    }

    box(12, 12, 108, 24);
    box(30, 60, 90, 120);
    final found = picturesIn(pixels, width, height, const [
      Rect.fromLTRB(.1, .07, .9, .15),
    ]);
    expect(found, hasLength(1));
    expect(found.single.top, closeTo(60 / 160, .03));
    expect(found.single.left, closeTo(30 / 120, .03));

    pixels.fillRange(0, pixels.length, 20);
    expect(picturesIn(pixels, width, height, const []), isEmpty);
    expect(
      picturesIn(pixels, width, height, const [], darkPage: true).single,
      const Rect.fromLTWH(0, 0, 1, 1),
    );
  });

  test('sounds are whole files that are not silent and do not click', () {
    for (final name in [...Sounds.names.keys, 'page']) {
      final bytes = makeSound(name, .5);
      final data = ByteData.sublistView(bytes);
      expect(String.fromCharCodes(bytes.take(4)), 'RIFF');
      expect(data.getUint32(40, Endian.little), bytes.length - 44);
      var most = 0;
      for (var i = 44; i < bytes.length; i += 2) {
        final value = data.getInt16(i, Endian.little).abs();
        if (value > most) most = value;
      }
      expect(most, inInclusiveRange(500, 32767), reason: name);
    }
  });

  testWidgets('the app fills the window under all layers around it', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => UpdateGate(
          active: false,
          bengali: false,
          beforeRestart: () async {},
          child: ComfortLayer(child: child!),
        ),
        home: const Scaffold(),
      ),
    );
    expect(tester.getSize(find.byType(ComfortLayer)), const Size(800, 600));
    expect(tester.getSize(find.byType(Scaffold)), const Size(800, 600));
  });

  testWidgets('touches are locked until the button is held', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => ComfortLayer(child: child!),
        home: Scaffold(
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(200, 200));
    expect(taps, 1);
    ComfortLayer.locked.value = true;
    await tester.pump();
    await tester.tapAt(const Offset(200, 200));
    expect(taps, 1);
    await tester.longPress(find.textContaining('unlock'));
    await tester.pump();
    expect(ComfortLayer.locked.value, isFalse);

    ComfortLayer.oneHanded.value = true;
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(Scaffold)).dy, greaterThan(100));
    ComfortLayer.oneHanded.value = false;
    await tester.pumpAndSettle();
  });

  testWidgets('gestures change the brightness and let taps through', (
    tester,
  ) async {
    Look.setGesture('edge', 'page');
    Look.setGesture('two', 'warmth');
    Look.setGesture('down', 'closeTab');
    final slid = <SlideTarget>[];
    final done = <String>[];
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                ),
              ),
              Positioned.fill(
                child: ReaderGestures(
                  onSlide: (target, by) {
                    slid.add(target);
                    return 50;
                  },
                  onAction: done.add,
                  atTop: () => true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tapAt(const Offset(300, 300));
    await tester.tapAt(const Offset(8, 300));
    expect(taps, 2);

    await tester.dragFrom(const Offset(8, 300), const Offset(0, -120));
    await tester.pump();
    expect(slid.toSet(), {SlideTarget.page});
    expect(find.text('50%'), findsOneWidget);

    slid.clear();
    final one = await tester.startGesture(const Offset(300, 300), pointer: 7);
    final two = await tester.startGesture(const Offset(400, 300), pointer: 8);
    for (var i = 0; i < 6; i++) {
      await one.moveBy(const Offset(0, -10));
      await two.moveBy(const Offset(0, -10));
    }
    await one.up();
    await two.up();
    expect(slid.toSet(), {SlideTarget.warmth});

    await tester.flingFrom(const Offset(300, 80), const Offset(0, 260), 2000);
    expect(done, ['down']);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('one paragraph after the other, and words', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FocusReader(
          first: 1,
          count: 2,
          load: (page) async => [
            (text: 'Page $page begins.', heading: false),
            (text: 'Page $page ends.', heading: false),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    Finder shows(String text) => find.textContaining(text, findRichText: true);
    expect(shows('Page 1 begins.'), findsOneWidget);
    for (final text in ['Page 1 ends.', 'Page 2 begins.']) {
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      expect(shows(text), findsOneWidget);
    }
    await tester.tap(find.text('Words'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('all choices can be opened', (tester) async {
    tester.view.physicalSize = const Size(1500, 9000);
    addTearDown(tester.view.reset);
    var section = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showLookSettings(context, section: section, onReset: () {}),
            child: const Text('open'),
          ),
        ),
      ),
    );
    final opened = <String>{};
    for (var i = 0; i < 9; i++) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final tiles = tester
          .widgetList<ExpansionTile>(find.byType(ExpansionTile))
          .toList();
      expect(tiles, hasLength(9));
      section = (tiles[i].key! as PageStorageKey<String>).value;
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: section);
      if (find.byType(Slider).evaluate().isNotEmpty ||
          find.byType(SwitchListTile).evaluate().isNotEmpty) {
        opened.add(section);
      }
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
    }
    expect(opened, hasLength(9));
  });
}
