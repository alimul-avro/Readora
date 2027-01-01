import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';

import '../bookmarks/android_documents.dart';

/// Reads text aloud with the voice of the system, without the internet.
abstract class Speech {
  factory Speech() => Platform.isWindows ? _WindowsSpeech() : _AndroidSpeech();

  /// Ends with true when all of [text] was read, and with false when it was stopped.
  Future<bool> speak(String text, {double rate = 1});
  void stop();
  void dispose();
}

/// The language of a text, as far as its letters tell. Null for Latin letters, which many
/// languages have: then the voice of the system is right.
String? languageOf(String text) {
  const scripts = {
    'bn': r'[\u0980-\u09FF]',
    'hi': r'[\u0900-\u097F]',
    'ar': r'[\u0600-\u06FF]',
    'ta': r'[\u0B80-\u0BFF]',
    'ru': r'[\u0400-\u04FF]',
    'ja': r'[\u3040-\u30FF]',
    'ko': r'[\uAC00-\uD7AF]',
    'zh': r'[\u4E00-\u9FFF]',
  };
  final letters = RegExp(r'\p{L}', unicode: true).allMatches(text).length;
  for (final MapEntry(key: language, value: script) in scripts.entries) {
    if (RegExp(script).allMatches(text).length > letters * .3 && letters > 0) {
      return language;
    }
  }
  return null;
}

class _AndroidSpeech implements Speech {
  @override
  Future<bool> speak(String text, {double rate = 1}) =>
      const AndroidDocuments().speak(text, rate, languageOf(text));

  @override
  void stop() => unawaited(
    const AndroidDocuments().stopSpeaking().catchError((Object _) {}),
  );

  @override
  void dispose() => stop();
}

/// The speech interface that is part of Windows (SAPI).
class _WindowsSpeech implements Speech {
  _WindowsSpeech() {
    final ole = DynamicLibrary.open('ole32.dll');
    ole.lookupFunction<
      Int32 Function(Pointer<Void>, Uint32),
      int Function(Pointer<Void>, int)
    >('CoInitializeEx')(nullptr, 2);
    final create = ole
        .lookupFunction<
          Int32 Function(
            Pointer<Uint8>,
            Pointer<Void>,
            Uint32,
            Pointer<Uint8>,
            Pointer<Pointer<Void>>,
          ),
          int Function(
            Pointer<Uint8>,
            Pointer<Void>,
            int,
            Pointer<Uint8>,
            Pointer<Pointer<Void>>,
          )
        >('CoCreateInstance');
    final ids = calloc<Uint8>(32);
    final out = calloc<Pointer<Void>>();
    try {
      // CLSID_SpVoice and IID_ISpVoice.
      ids.asTypedList(32).setAll(0, const [
        0x77, 0x93, 0x74, 0x96, 0x91, 0x33, 0xD2, 0x11, //
        0x9E, 0xE3, 0x00, 0xC0, 0x4F, 0x79, 0x73, 0x96,
        0x74, 0xDF, 0x44, 0x6C, 0xB9, 0x72, 0x92, 0x49,
        0xA1, 0xEC, 0xEF, 0x99, 0x6E, 0x04, 0x22, 0xD4,
      ]);
      if (create(ids, nullptr, 0x17, ids + 16, out) != 0) {
        throw StateError('Windows has no voice to read with.');
      }
      _voice = out.value;
    } finally {
      calloc.free(ids);
      calloc.free(out);
    }
  }

  static const _async = 1, _purge = 2, _plainText = 16;

  Pointer<Void> _voice = nullptr;
  int _run = 0;

  Pointer<NativeFunction<T>> _method<T extends Function>(int index) =>
      Pointer<NativeFunction<T>>.fromAddress(
        (_voice.cast<Pointer<IntPtr>>().value + index).value,
      );

  int _speak(Pointer<Utf16> text, int flags) =>
      _method<
            Int32 Function(
              Pointer<Void>,
              Pointer<Utf16>,
              Uint32,
              Pointer<Uint32>,
            )
          >(20)
          .asFunction<
            int Function(Pointer<Void>, Pointer<Utf16>, int, Pointer<Uint32>)
          >()(_voice, text, flags, nullptr);

  @override
  Future<bool> speak(String text, {double rate = 1}) async {
    if (_voice == nullptr) return false;
    final run = ++_run;
    // Windows counts from -10, a third of the speed, to 10, three times the speed.
    final speed = (math.log(rate) / math.log(3) * 10).round().clamp(-10, 10);
    _method<Int32 Function(Pointer<Void>, Int32)>(28)
        .asFunction<int Function(Pointer<Void>, int)>()(_voice, speed);
    final words = text.toNativeUtf16();
    try {
      if (_speak(words, _async | _purge | _plainText) < 0) {
        throw StateError('Windows could not read this aloud.');
      }
      final wait = _method<Int32 Function(Pointer<Void>, Uint32)>(32)
          .asFunction<int Function(Pointer<Void>, int)>();
      do {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (run != _run || _voice == nullptr) return false;
      } while (wait(_voice, 0) == 1);
      return true;
    } finally {
      calloc.free(words);
    }
  }

  @override
  void stop() {
    _run++;
    if (_voice != nullptr) _speak(nullptr, _async | _purge);
  }

  @override
  void dispose() {
    stop();
    if (_voice == nullptr) return;
    _method<Uint32 Function(Pointer<Void>)>(2)
        .asFunction<int Function(Pointer<Void>)>()(_voice);
    _voice = nullptr;
  }
}
