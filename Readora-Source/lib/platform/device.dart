import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

/// What Readora asks the device about, and a few switches of its window.
abstract final class Device {
  static const _channel = MethodChannel('app.readora/saf');

  /// Whether the device runs on a battery that is nearly empty, or is told to save power.
  static Future<bool> lowBattery() async {
    try {
      if (Platform.isAndroid) {
        final state = await _channel.invokeMapMethod<String, Object?>('device');
        final level = state?['battery'];
        return state?['charging'] != true &&
            (state?['saver'] == true || level is int && level < 20);
      }
      if (!Platform.isWindows) return false;
      final status = calloc<Uint8>(12);
      try {
        final read = _kernel
            .lookupFunction<
              Int32 Function(Pointer<Uint8>),
              int Function(Pointer<Uint8>)
            >('GetSystemPowerStatus');
        if (read(status) == 0) return false;
        final (onMains, level, saver) = (status[0] == 1, status[2], status[3]);
        // 255 means that it isn't known, as in a computer without a battery.
        return !onMains && (saver == 1 || level < 20);
      } finally {
        calloc.free(status);
      }
    } catch (_) {
      return false;
    }
  }

  /// How full the battery is, in percent. Null without one.
  static Future<int?> battery() async => (await _power())?.$1;

  static Future<bool> savingPower() async => (await _power())?.$2 ?? false;

  static Future<(int?, bool)?> _power() async {
    try {
      if (Platform.isAndroid) {
        final state = await _channel.invokeMapMethod<String, Object?>('device');
        return (state?['battery'] as int?, state?['saver'] == true);
      }
      if (!Platform.isWindows) return null;
      final status = calloc<Uint8>(12);
      try {
        final read = _kernel
            .lookupFunction<
              Int32 Function(Pointer<Uint8>),
              int Function(Pointer<Uint8>)
            >('GetSystemPowerStatus');
        if (read(status) == 0) return null;
        return (status[2] > 100 ? null : status[2], status[3] == 1);
      } finally {
        calloc.free(status);
      }
    } catch (_) {
      return null;
    }
  }

  /// The free space where [path] is, in bytes. Null when that can't be found.
  static Future<int?> freeSpace(String path) async {
    try {
      if (Platform.isAndroid) {
        final state = await _channel.invokeMapMethod<String, Object?>('device');
        return (state?['free'] as num?)?.toInt();
      }
      if (!Platform.isWindows) return null;
      final folder = File(path).parent.path.toNativeUtf16();
      final free = calloc<Uint64>();
      try {
        final read = _kernel
            .lookupFunction<
              Int32 Function(
                Pointer<Utf16>,
                Pointer<Uint64>,
                Pointer<Uint64>,
                Pointer<Uint64>,
              ),
              int Function(
                Pointer<Utf16>,
                Pointer<Uint64>,
                Pointer<Uint64>,
                Pointer<Uint64>,
              )
            >('GetDiskFreeSpaceExW');
        return read(folder, free, nullptr, nullptr) == 0 ? null : free.value;
      } finally {
        calloc.free(folder);
        calloc.free(free);
      }
    } catch (_) {
      return null;
    }
  }

  /// Keeps what is on screen out of screenshots and recordings while [hide].
  static Future<void> hideContent(bool hide) async {
    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod<void>('secureScreen', {'on': hide});
      } else if (Platform.isWindows) {
        final window = await windowManager.getId();
        DynamicLibrary.open('user32.dll').lookupFunction<
          Int32 Function(IntPtr, Uint32),
          int Function(int, int)
        >('SetWindowDisplayAffinity')(window, hide ? 0x11 : 0);
      }
    } catch (_) {
      // Old systems can't do it.
    }
  }

  /// Stops copying a document that is being opened.
  static Future<void> cancelOpening() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('cancelOpening');
    } catch (_) {
      // It then opens after all.
    }
  }

  /// Opens a web address in the browser, or an address for mail in the mail app.
  static Future<bool> openLink(Uri link) async {
    if (!const {'http', 'https', 'mailto'}.contains(link.scheme)) return false;
    try {
      if (Platform.isAndroid) {
        return await _channel.invokeMethod<bool>('openLink', {
              'uri': link.toString(),
            }) ??
            false;
      }
      if (!Platform.isWindows) return false;
      final verb = 'open'.toNativeUtf16();
      final target = link.toString().toNativeUtf16();
      try {
        final open = DynamicLibrary.open('shell32.dll')
            .lookupFunction<
              IntPtr Function(
                IntPtr,
                Pointer<Utf16>,
                Pointer<Utf16>,
                Pointer<Utf16>,
                Pointer<Utf16>,
                Int32,
              ),
              int Function(
                int,
                Pointer<Utf16>,
                Pointer<Utf16>,
                Pointer<Utf16>,
                Pointer<Utf16>,
                int,
              )
            >('ShellExecuteW');
        return open(0, verb, target, nullptr, nullptr, 1) > 32;
      } finally {
        calloc.free(verb);
        calloc.free(target);
      }
    } catch (_) {
      return false;
    }
  }

  static DynamicLibrary get _kernel => DynamicLibrary.open('kernel32.dll');
}
