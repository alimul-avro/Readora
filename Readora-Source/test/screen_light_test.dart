import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:readora/core/look.dart';
import 'package:readora/platform/screen_light.dart';
import 'package:readora/reader/reading_filters.dart';

void main() {
  test('steps go along full tens and stay on the screen', () async {
    var level = .64;
    final light = ScreenLight(
      read: () async => level,
      write: (next) async {
        level = next!;
        return true;
      },
    );
    await light.change(ScreenLight.step);
    expect(level, closeTo(.7, .001));
    await light.change(ScreenLight.step);
    expect(level, closeTo(.8, .001));
    await light.change(-ScreenLight.step);
    expect(level, closeTo(.7, .001));
    for (var i = 0; i < 12; i++) {
      await light.change(-ScreenLight.step);
    }
    expect(level, ScreenLight.least);
    // Below that, only the app gets darker, and brighter again first.
    expect(Look.dim.value, greaterThan(.3));
    while (Look.dim.value > 0) {
      await light.change(ScreenLight.step);
      expect(level, ScreenLight.least);
    }
    await light.change(ScreenLight.step);
    expect(level, closeTo(.1, .001));
  });

  test(
    'of many changes only the last is sent, and a screen can refuse',
    () async {
      final sent = <double?>[];
      final gate = Completer<void>();
      final light = ScreenLight(
        read: () async => .5,
        write: (next) async {
          sent.add(next);
          await gate.future;
          return sent.length < 3;
        },
      );
      final first = light.set(.2);
      unawaited(light.set(.3));
      unawaited(light.set(.4));
      gate.complete();
      await first;
      expect(sent, [.2, .4]);
      await light.set(.6);
      expect(light.unavailable, isTrue);
    },
  );

  test('reading modes turn white into their paper and keep text readable', () {
    List<double> through(List<double> m, double r, double g, double b) => [
      for (var row = 0; row < 3; row++)
        (m[row * 5] * r +
                m[row * 5 + 1] * g +
                m[row * 5 + 2] * b +
                m[row * 5 + 4])
            .clamp(0, 255),
    ];
    double light(List<double> c) => c[0] * .2126 + c[1] * .7152 + c[2] * .0722;
    for (final mode in PdfReadingFilter.values.skip(1)) {
      final m = ReadingFilterSettings(filter: mode).colorMatrix()!;
      final paper = light(through(m, 255, 255, 255));
      final ink = light(through(m, 0, 0, 0));
      expect(mode.dark ? ink > paper : paper > ink, isTrue, reason: mode.name);
      expect((paper - ink).abs(), greaterThan(80), reason: mode.name);
    }
    final black = const ReadingFilterSettings(filter: PdfReadingFilter.black)
        .colorMatrix()!;
    expect(through(black, 255, 255, 255), everyElement(closeTo(0, .01)));
    final [red, green, blue] = through(black, 200, 0, 0);
    expect(red > green && red > blue, isTrue);
  });
}
