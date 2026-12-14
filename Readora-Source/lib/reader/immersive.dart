import 'dart:io';

import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

/// Platform-aware borderless reading mode.
///
/// Windows uses the native borderless full-screen state (the window stays
/// resizable, movable and closable through the in-app controls and Escape).
/// Android uses the immersive sticky system-UI mode so the reader gets the
/// whole display while a single edge swipe still reveals the system bars.
abstract final class ImmersiveMode {
  static Future<void> enter() async {
    if (Platform.isWindows) {
      try {
        await windowManager.setFullScreen(true);
      } catch (_) {
        // Window integration is optional; the in-app layout still expands.
      }
    } else if (Platform.isAndroid) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  static Future<void> exit() async {
    if (Platform.isWindows) {
      try {
        await windowManager.setFullScreen(false);
      } catch (_) {
        // See enter().
      }
    } else if (Platform.isAndroid) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  /// Restores Android's normal edge-to-edge layout when a document closes.
  static Future<void> resetSystemUi() async {
    if (Platform.isAndroid) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }
}
