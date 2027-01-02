import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path_provider/path_provider.dart';

import '../core/look.dart';
import 'senses.dart';

/// Quiet sounds while reading. They are made here, so the app stays small.
abstract final class Sounds {
  static const names = {
    'rain': 'Rain',
    'waves': 'Waves',
    'wind': 'Soft wind',
    'noise': 'Even noise',
  };

  static String _playing = '';
  static bool _resting = false;
  static int _run = 0;

  /// Plays what is chosen, or stops.
  static Future<void> follow({bool? resting}) async {
    _resting = resting ?? _resting;
    final sound = _resting ? '' : Look.sound.value;
    final level = (Look.soundLevel.value * 10).round().clamp(1, 10);
    final wanted = names.containsKey(sound) ? '$sound-$level' : '';
    if (wanted == _playing) return;
    _playing = wanted;
    final run = ++_run;
    if (wanted.isEmpty) {
      Platform.isWindows ? _windows(null) : await Senses.stopSound();
      return;
    }
    final file = await _file(wanted, sound, level / 10);
    if (run != _run || file == null) return;
    Platform.isWindows ? _windows(file) : await Senses.play(file, loop: true);
  }

  /// The sound of one page, for a moment.
  static Future<void> page() async {
    final file = await _file('page', 'page', .5);
    if (file == null) return;
    if (!Platform.isWindows) {
      await Senses.play(file, loop: false);
      return;
    }
    // The other way to play has only one sound at a time.
    _command('close readorapage');
    _command('open "$file" type waveaudio alias readorapage');
    _command('play readorapage from 0');
  }

  static Future<String?> _file(String name, String sound, double level) async {
    try {
      final folder = await getApplicationCacheDirectory();
      final file = File(
        '${folder.path}${Platform.pathSeparator}sound-$name.wav',
      );
      if (!file.existsSync()) {
        final bytes = await Isolate.run(() => makeSound(sound, level));
        await folder.create(recursive: true);
        await file.writeAsBytes(bytes, flush: true);
      }
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static DynamicLibrary get _winmm => DynamicLibrary.open('winmm.dll');

  static void _windows(String? file) {
    final path = file?.toNativeUtf16() ?? nullptr;
    try {
      // From a file, over and over, without waiting, and nothing when it is missing.
      _winmm.lookupFunction<
        Int32 Function(Pointer<Utf16>, IntPtr, Uint32),
        int Function(Pointer<Utf16>, int, int)
      >('PlaySoundW')(path, 0, file == null ? 0 : 0x2000B);
    } catch (_) {
      // Reading goes on without the sound.
    } finally {
      if (path != nullptr) calloc.free(path);
    }
  }

  static void _command(String text) {
    final command = text.toNativeUtf16();
    try {
      _winmm.lookupFunction<
        Uint32 Function(Pointer<Utf16>, Pointer<Utf16>, Uint32, IntPtr),
        int Function(Pointer<Utf16>, Pointer<Utf16>, int, int)
      >('mciSendStringW')(command, nullptr, 0, 0);
    } catch (_) {
      // See above.
    } finally {
      calloc.free(command);
    }
  }
}

/// Makes a sound as a WAV file. All but the one of a page end where they begin.
Uint8List makeSound(String sound, double level) {
  const rate = 22050;
  final random = math.Random(sound.hashCode);
  double noise() => random.nextDouble() * 2 - 1;
  final page = sound == 'page';
  final length = page ? rate ~/ 4 : rate * 10;
  final over = page ? 0 : rate;
  final samples = Float64List(length + over);
  var slow = 0.0, slower = 0.0, drop = 0.0;
  for (var i = 0; i < samples.length; i++) {
    final white = noise();
    slow += (white - slow) * .18;
    slower += (white - slower) * .025;
    final time = i / rate;
    samples[i] = switch (sound) {
      'rain' => () {
        if (random.nextInt(900) == 0) drop = .5 + random.nextDouble() * .5;
        drop *= .985;
        return (white - slow) * .22 + slow * .25 + drop * noise() * .5;
      }(),
      'waves' =>
        slower * 2.6 * (.35 + .65 * math.pow(math.sin(math.pi * time / 5), 2)) +
            (white - slow) *
                .07 *
                math.pow(math.sin(math.pi * time / 5), 6).toDouble(),
      'wind' =>
        slower * 2.6 * (.55 + .45 * math.sin(2 * math.pi * time / 10 * 3)),
      'page' =>
        (white - slow) *
            .7 *
            math.sin(math.pi * i / length) *
            (.6 + .4 * math.sin(i / 90)),
      _ => slow * .9,
    };
  }
  final data = ByteData(44 + length * 2);
  void text(int at, String value) {
    for (var i = 0; i < value.length; i++) {
      data.setUint8(at + i, value.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + length * 2, Endian.little);
  text(8, 'WAVEfmt ');
  data
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, length * 2, Endian.little);
  for (var i = 0; i < length; i++) {
    var value = samples[i];
    if (i < over) {
      // The beginning fades in over what comes after the end, so that nothing clicks.
      final way = i / over;
      value = value * math.sqrt(way) + samples[length + i] * math.sqrt(1 - way);
    }
    data.setInt16(
      44 + i * 2,
      (value * level * 30000).round().clamp(-32767, 32767),
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}
