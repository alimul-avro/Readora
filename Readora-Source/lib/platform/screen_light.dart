import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

/// The brightness of the screen itself, not of the pages.
///
/// On Windows it is that of the monitor with the window, and stays when Readora closes. On Android
/// it applies while Readora is in front, which needs no permission.
class ScreenLight extends ChangeNotifier {
  ScreenLight({
    Future<double?> Function()? read,
    Future<bool> Function(double? level)? write,
  }) : _read = read ?? _readDevice,
       _write = write ?? _writeDevice;

  static ScreenLight instance = ScreenLight();

  static const double step = .1;

  /// A screen that is fully dark could not be made brighter again.
  static const double least = .01;

  final Future<double?> Function() _read;
  final Future<bool> Function(double? level) _write;

  double? _level;
  bool _known = false;
  bool _own = false;
  double? _wanted;
  bool _writing = false;

  /// From 0 to 1, or null when it isn't known.
  double? get level => _level;

  /// Whether the screen was asked and can't be changed.
  bool get unavailable => _known && _level == null;

  /// Whether Readora has a brightness of its own, other than that of the device.
  bool get own => Platform.isAndroid && _own;

  Future<void> refresh() async {
    if (_writing) return;
    final found = await _read();
    if (_writing) return;
    _known = true;
    _level = found;
    notifyListeners();
  }

  /// Steps go along full tens, such as from 64 % to 70 %.
  Future<void> change(double by) async {
    if (_level == null) await refresh();
    final now = _level;
    if (now == null) return;
    final tens = now / step;
    final next = by > 0
        ? (tens + 1.0001).floorToDouble()
        : (tens - 1.0001).ceilToDouble();
    await set(next * step);
  }

  /// Monitors answer slowly, so of many changes only the last one is sent.
  Future<void> set(double level) async {
    _level = _wanted = level.clamp(least, 1.0);
    _own = true;
    notifyListeners();
    if (_writing) return;
    _writing = true;
    try {
      while (_wanted != null) {
        final next = _wanted;
        _wanted = null;
        if (!await _write(next)) {
          _wanted = null;
          _level = null;
          _known = true;
        }
      }
    } finally {
      _writing = false;
    }
    notifyListeners();
  }

  /// Leaves the brightness to the device again.
  Future<void> followDevice() async {
    _own = false;
    await _write(null);
    await refresh();
  }

  static const _channel = MethodChannel('app.readora/saf');

  static Future<double?> _readDevice() async {
    try {
      if (Platform.isAndroid) {
        return (await _channel.invokeMethod<num>('brightness'))?.toDouble();
      }
      if (!Platform.isWindows) return null;
      final window = await windowManager.getId();
      return await Isolate.run(() => _windows(window, null));
    } catch (_) {
      return null;
    }
  }

  static Future<bool> _writeDevice(double? level) async {
    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod<num>('brightness', {'level': level ?? -1});
        return true;
      }
      if (!Platform.isWindows || level == null) return false;
      final window = await windowManager.getId();
      return await Isolate.run(() => _windows(window, level)) != null;
    } catch (_) {
      return false;
    }
  }
}

/// Reads the brightness, or sets it to [level]. Null when the screen can't do that.
double? _windows(int window, double? level) =>
    _monitor(window, level) ?? _laptop(level);

/// A monitor with a cable, which is asked over that cable (DDC/CI).
double? _monitor(int window, double? level) {
  final user = DynamicLibrary.open('user32.dll');
  final dxva = DynamicLibrary.open('dxva2.dll');
  final screen = user
      .lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>(
        'MonitorFromWindow',
      )(window, 2);
  final count = calloc<Uint32>();
  final values = calloc<Uint32>(3);
  Pointer<Uint8> monitors = nullptr;
  try {
    final counted = dxva
        .lookupFunction<
          Int32 Function(IntPtr, Pointer<Uint32>),
          int Function(int, Pointer<Uint32>)
        >('GetNumberOfPhysicalMonitorsFromHMONITOR')(screen, count);
    if (counted == 0 || count.value == 0) return null;
    // Each has a handle and a name of 128 characters.
    const size = 8 + 256;
    monitors = calloc<Uint8>(size * count.value);
    final found = dxva
        .lookupFunction<
          Int32 Function(IntPtr, Uint32, Pointer<Uint8>),
          int Function(int, int, Pointer<Uint8>)
        >('GetPhysicalMonitorsFromHMONITOR')(screen, count.value, monitors);
    if (found == 0) return null;
    try {
      final read = dxva
          .lookupFunction<
            Int32 Function(
              IntPtr,
              Pointer<Uint32>,
              Pointer<Uint32>,
              Pointer<Uint32>,
            ),
            int Function(int, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>)
          >('GetMonitorBrightness');
      final write = dxva
          .lookupFunction<
            Int32 Function(IntPtr, Uint32),
            int Function(int, int)
          >('SetMonitorBrightness');
      double? result;
      for (var i = 0; i < count.value; i++) {
        final monitor = (monitors + i * size).cast<IntPtr>().value;
        if (read(monitor, values, values + 1, values + 2) == 0) continue;
        final (least, now, most) = (values[0], values[1], values[2]);
        if (most <= least) continue;
        if (level == null) return (now - least) / (most - least);
        final next = least + ((most - least) * level).round();
        if (write(monitor, next) != 0) result = level;
      }
      return result;
    } finally {
      dxva.lookupFunction<
        Int32 Function(Uint32, Pointer<Uint8>),
        int Function(int, Pointer<Uint8>)
      >('DestroyPhysicalMonitors')(count.value, monitors);
    }
  } finally {
    calloc.free(count);
    calloc.free(values);
    if (monitors != nullptr) calloc.free(monitors);
  }
}

/// The screen of a laptop or tablet.
double? _laptop(double? level) {
  final kernel = DynamicLibrary.open('kernel32.dll');
  final name = r'\\.\LCD'.toNativeUtf16();
  final data = calloc<Uint8>(256);
  final got = calloc<Uint32>();
  final screen = kernel
      .lookupFunction<
        IntPtr Function(
          Pointer<Utf16>,
          Uint32,
          Uint32,
          Pointer<Void>,
          Uint32,
          Uint32,
          IntPtr,
        ),
        int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int, int)
      >('CreateFileW')(name, 0xC0000000, 3, nullptr, 3, 0, 0);
  try {
    if (screen == -1) return null;
    final control = kernel
        .lookupFunction<
          Int32 Function(
            IntPtr,
            Uint32,
            Pointer<Uint8>,
            Uint32,
            Pointer<Uint8>,
            Uint32,
            Pointer<Uint32>,
            Pointer<Void>,
          ),
          int Function(
            int,
            int,
            Pointer<Uint8>,
            int,
            Pointer<Uint8>,
            int,
            Pointer<Uint32>,
            Pointer<Void>,
          )
        >('DeviceIoControl');
    // The steps that the screen has, such as 0, 10, 20 … 100.
    if (control(screen, 0x230494, nullptr, 0, data, 256, got, nullptr) == 0 ||
        got.value == 0) {
      return null;
    }
    final steps = [for (var i = 0; i < got.value; i++) data[i]];
    final most = steps.reduce((a, b) => a > b ? a : b);
    if (most == 0) return null;
    if (level == null) {
      if (control(screen, 0x230498, nullptr, 0, data, 3, got, nullptr) == 0) {
        return null;
      }
      // First which of the two counts: 1 on mains, 2 on battery.
      return (data[0] == 2 ? data[2] : data[1]) / most;
    }
    final wanted = level * most;
    final next = steps.reduce(
      (a, b) => (a - wanted).abs() <= (b - wanted).abs() ? a : b,
    );
    data[0] = 3;
    data[1] = data[2] = next;
    return control(screen, 0x23049C, data, 3, nullptr, 0, got, nullptr) == 0
        ? null
        : level;
  } finally {
    if (screen != -1) {
      kernel.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'CloseHandle',
      )(screen);
    }
    calloc.free(name);
    calloc.free(data);
    calloc.free(got);
  }
}
