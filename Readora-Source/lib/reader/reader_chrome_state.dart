import 'dart:async';

import 'package:flutter/foundation.dart';

/// Snapshot of the reader chrome captured immediately before entering Android
/// two-tap clean-reading mode so the second tap restores the exact prior state.
class CleanReadingSnapshot {
  const CleanReadingSnapshot({
    required this.toolbarVisible,
    required this.toolbarCollapsedToBubble,
    required this.bookmarkPanelOpen,
    required this.searchVisible,
    required this.markupActive,
    required this.wasImmersive,
  });

  final bool toolbarVisible;
  final bool toolbarCollapsedToBubble;
  final bool bookmarkPanelOpen;
  final bool searchVisible;
  final bool markupActive;
  final bool wasImmersive;
}

/// Independent inactivity auto-hide controller for the floating bookmark panel.
///
/// Completely decoupled from `ToolbarVisibilityController`: enabling,
/// disabling, or changing the delay of bookmark auto-hide never alters the
/// toolbar's auto-hide state.
class BookmarkAutoHideController extends ChangeNotifier {
  BookmarkAutoHideController({
    bool autoHideEnabled = false,
    Duration autoHideDelay = defaultDelay,
    this.onAutoHideTriggered,
  }) : _enabled = autoHideEnabled,
       _delay = _clampDelay(autoHideDelay);

  static const Duration defaultDelay = Duration(milliseconds: 5000);
  static const Duration minDelay = Duration(milliseconds: 1500);
  static const Duration maxDelay = Duration(milliseconds: 20000);

  static const List<Duration> delayPresets = [
    Duration(milliseconds: 2000),
    Duration(milliseconds: 3000),
    Duration(milliseconds: 5000),
    Duration(milliseconds: 8000),
    Duration(milliseconds: 12000),
    Duration(milliseconds: 15000),
  ];

  /// Invoked when the inactivity countdown expires while the panel is open,
  /// collapsing the panel cleanly to its floating bookmark bubble.
  VoidCallback? onAutoHideTriggered;

  bool _enabled;
  Duration _delay;
  bool _panelOpen = false;
  bool _pointerInside = false;
  bool _paused = false;
  Timer? _timer;

  bool get autoHideEnabled => _enabled;
  Duration get autoHideDelay => _delay;

  static Duration _clampDelay(Duration value) {
    final ms = value.inMilliseconds.clamp(
      minDelay.inMilliseconds,
      maxDelay.inMilliseconds,
    );
    return Duration(milliseconds: ms);
  }

  void configure({bool? enabled, Duration? delay}) {
    var changed = false;
    if (enabled != null && enabled != _enabled) {
      _enabled = enabled;
      changed = true;
    }
    if (delay != null) {
      final clamped = _clampDelay(delay);
      if (clamped != _delay) {
        _delay = clamped;
        changed = true;
      }
    }
    if (!changed) return;

    if (_enabled && _panelOpen && !_pointerInside && !_paused) {
      _schedule();
    } else if (!_enabled) {
      _cancel();
    }
    notifyListeners();
  }

  void onPanelOpened() {
    _panelOpen = true;
    _pointerInside = false;
    if (_enabled && !_paused) {
      _schedule();
    }
  }

  void onPanelClosed() {
    _panelOpen = false;
    _pointerInside = false;
    _cancel();
  }

  void onPanelInteraction() {
    if (!_panelOpen || !_enabled || _paused) return;
    if (!_pointerInside) {
      _schedule();
    }
  }

  void onPointerEnter() {
    _pointerInside = true;
    _cancel();
  }

  void onPointerExit() {
    _pointerInside = false;
    if (_panelOpen && _enabled && !_paused) {
      _schedule();
    }
  }

  void setPaused(bool paused) {
    if (_paused == paused) return;
    _paused = paused;
    if (_paused) {
      _cancel();
    } else if (_panelOpen && _enabled && !_pointerInside) {
      _schedule();
    }
  }

  void _schedule() {
    _cancel();
    if (!_enabled || !_panelOpen || _pointerInside || _paused) return;
    _timer = Timer(_delay, () {
      if (!_enabled || !_panelOpen || _pointerInside || _paused) return;
      _panelOpen = false;
      onAutoHideTriggered?.call();
    });
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }
}

/// Explicit state machine for **Android two-tap clean-reading mode**.
///
/// * First tap on the PDF reading area captures [CleanReadingSnapshot] and
///   hides ALL reading UI (toolbar, bookmark panel, toolbar bubble, bookmark
///   bubble, overlays) without mutating any persisted user preferences.
/// * Second tap restores the **exact** saved snapshot (if the toolbar was a
///   bubble it returns as a bubble; if it was independently auto-hidden it
///   remains auto-hidden with its dedicated top reveal pill intact!).
class CleanReadingController extends ChangeNotifier {
  bool _active = false;
  CleanReadingSnapshot? _snapshot;

  bool get active => _active;
  CleanReadingSnapshot? get snapshot => _snapshot;

  /// First tap: enters clean-reading mode and stores [currentSnapshot].
  /// Returns `false` if already in clean-reading mode.
  bool enter(CleanReadingSnapshot currentSnapshot) {
    if (_active) return false;
    _snapshot = currentSnapshot;
    _active = true;
    notifyListeners();
    return true;
  }

  /// Second tap (or back button): exits clean-reading mode and returns the
  /// exact pre-clean-reading snapshot to restore, or `null` if not active.
  CleanReadingSnapshot? exit() {
    if (!_active) return null;
    final restored = _snapshot;
    _snapshot = null;
    _active = false;
    notifyListeners();
    return restored;
  }

  /// Resets state cleanly when closing a document.
  void reset() {
    if (!_active && _snapshot == null) return;
    _snapshot = null;
    _active = false;
    notifyListeners();
  }
}
