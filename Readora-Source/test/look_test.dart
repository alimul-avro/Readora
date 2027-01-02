import 'package:flutter_test/flutter_test.dart';
import 'package:readora/core/look.dart';
import 'package:readora/core/preferences.dart';
import 'package:readora/reader/document_view.dart';
import 'package:readora/reader/reading_filters.dart';

List<double> through(List<double> m, List<double> color) => [
  for (var row = 0; row < 3; row++)
    (m[row * 5] * color[0] +
            m[row * 5 + 1] * color[1] +
            m[row * 5 + 2] * color[2] +
            m[row * 5 + 4])
        .clamp(0, 255),
];

void main() {
  setUp(() => Preferences.instance.attach(null, (_, _) async {}));

  test('a mode fits into a code, and a wrong code is refused', () {
    const mode = ReadingFilterSettings(
      brightness: .8,
      filter: PdfReadingFilter.forest,
      own: (paper: 0x102030, ink: 0xF0E0D0),
      strength: .7,
      contrast: 1.2,
      warmth: -.4,
      lessBlue: .5,
      clean: true,
    );
    final code = mode.code;
    final read = ReadingFilterSettings.fromCode(' $code ')!;
    expect(read.code, code);
    expect(read.own, mode.own);
    expect(read.dark, isTrue);
    expect(read.warmth, closeTo(-.4, .001));
    expect(ReadingFilterSettings.fromCode('hello'), isNull);
    final wrong = code.replaceRange(4, 5, code[4] == 'A' ? 'B' : 'A');
    expect(ReadingFilterSettings.fromCode(wrong), isNull);
    final view = DocumentView.decode(
      const DocumentView(filters: mode, light: .3).encode(),
    );
    expect(view.filters!.code, code);
    expect(view.light, .3);
  });

  test('own colors become the paper and the ink', () {
    for (final (paper, ink) in [(0xF5EBD7, 0x2B2118), (0x101820, 0xD0D8E0)]) {
      final m = ReadingFilterSettings(own: (paper: paper, ink: ink))
          .colorMatrix()!;
      int color(List<double> c) =>
          c[0].round() << 16 | c[1].round() << 8 | c[2].round();
      expect(color(through(m, [255, 255, 255])), paper);
      expect(color(through(m, [0, 0, 0])), ink);
    }
  });

  test('a picture looks as it is after a dark mode', () {
    for (final mode in [
      PdfReadingFilter.smartDark,
      PdfReadingFilter.inverted,
      PdfReadingFilter.midnight,
    ]) {
      final settings = ReadingFilterSettings(filter: mode);
      final back = settings.pictureMatrix()!;
      final seen = through(
        settings.colorMatrix()!,
        through(back, [120, 130, 110]),
      );
      for (final (i, value) in [120, 130, 110].indexed) {
        expect(seen[i], closeTo(value, 12), reason: mode.name);
      }
    }
    expect(
      const ReadingFilterSettings(filter: PdfReadingFilter.sepia)
          .pictureMatrix(),
      isNull,
    );
    expect(
      const ReadingFilterSettings(filter: PdfReadingFilter.red).pictureMatrix(),
      isNull,
    );
  });

  test('help for color blindness leaves white, black and gray alone', () {
    for (final help in [1, 2]) {
      final m = const ReadingFilterSettings().colorMatrix(help: help)!;
      for (final gray in [0.0, 128.0, 255.0]) {
        for (final value in through(m, [gray, gray, gray])) {
          expect(value, closeTo(gray, 3));
        }
      }
    }
  });

  test('the night may lie around midnight, and profiles know their time', () {
    expect(Look.inSpan(23 * 60, 1110, 390), isTrue);
    expect(Look.inSpan(12 * 60, 1110, 390), isFalse);
    expect(Look.inSpan(60, 1110, 390), isTrue);
    const all = [
      Profile('Morning', {}, from: 7 * 60),
      Profile('Bed', {}, from: 22 * 60),
      Profile('Any', {}),
    ];
    expect(Profile.at(DateTime(2027, 1, 2, 8), all)!.name, 'Morning');
    expect(Profile.at(DateTime(2027, 1, 2, 3), all)!.name, 'Bed');
    expect(Profile.at(DateTime(2027, 1, 2, 8), [all.last]), isNull);
  });

  test('a profile brings the look back, and a reset leaves the rest', () {
    Look.corners.value = 12;
    Look.paper.value = true;
    Preferences.instance.addSearch('kept');
    Profile.keep([Profile('Mine', Look.snapshot(), from: 90)]);
    Look.reset();
    expect(Look.corners.value, 0);
    expect(Preferences.instance.searches, ['kept']);
    expect(Profile.all.single.from, 90);
    Look.take(Profile.all.single.values);
    expect(Look.corners.value, 12);
    expect(Look.paper.value, isTrue);
  });

  test('the study toolbar has its own buttons and order', () {
    final p = Preferences.instance;
    p.showTool('search', false);
    Look.toolbarSet.value = 'study';
    expect(p.hiddenTools.contains('search'), isFalse);
    p
      ..showTool('rotate', true)
      ..toolOrder = ['markup', 'pages'];
    expect(p.hiddenTools.contains('rotate'), isFalse);
    Look.toolbarSet.value = 'reading';
    expect(p.hiddenTools, {'search'});
    expect(p.toolOrder, isEmpty);
  });
}
