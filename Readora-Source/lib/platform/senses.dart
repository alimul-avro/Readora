import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// What a phone feels, and what it can play and keep quiet. Does nothing on Windows.
abstract final class Senses {
  static const _channel = MethodChannel('app.readora/senses');

  /// How bright it is around the phone, in lux. Null until it is known.
  static double? lux;
  static VoidCallback? onLight;
  static VoidCallback? onShake;
  static (bool, bool) _asked = (false, false);

  /// Starts or stops feeling. The sensors use power only while they are on.
  static Future<void> feel({required bool light, required bool shake}) async {
    if (!Platform.isAndroid || _asked == (light, shake)) return;
    _asked = (light, shake);
    if (!light) lux = null;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'light':
          lux = (call.arguments as num?)?.toDouble();
          onLight?.call();
        case 'shake':
          onShake?.call();
      }
    });
    await _call<void>('feel', {'light': light, 'shake': shake});
  }

  /// Plays a file, over and over when [loop] is true.
  static Future<void> play(String path, {required bool loop}) =>
      _call<void>('play', {'path': path, 'loop': loop});

  static Future<void> stopSound() => _call<void>('stop');

  /// Keeps notifications quiet. False when the person has to allow that first, which the phone
  /// then asks for.
  static Future<bool> quiet(bool on, {bool ask = true}) async =>
      await _call<bool>('quiet', {'on': on, 'ask': ask}) ?? true;

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } catch (_) {
      // A phone without it goes on without it.
      return null;
    }
  }
}
