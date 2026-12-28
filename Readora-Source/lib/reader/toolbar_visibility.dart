import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Platform-aware controller for the unified top reading toolbar's visibility
/// and optional auto-hide behavior.
///
/// * **Windows**: When auto-hide is enabled, the toolbar shows when opening a
///   document, hides after [autoHideDelay] of inactivity, reveals when the
///   mouse enters the top-edge/toolbar hot zone, and hides again after
///   [autoHideDelay] once the pointer leaves. When disabled, it stays visible
///   until manually hidden.
/// * **Android**: Uses a strict tap-to-toggle reveal model. Tapping the PDF
///   reading canvas NEVER reveals a hidden toolbar. When auto-hide is enabled,
///   the toolbar hides after [autoHideDelay] and can only be revealed via the
///   dedicated top-position reveal target; once revealed, auto-hide resumes.
///   When auto-hide is disabled, the toolbar stays visible until manually
///   toggled via its dedicated visibility control.
class ToolbarVisibilityController extends ChangeNotifier {
  ToolbarVisibilityController({
    bool? isAndroidOverride,
    bool autoHideEnabled = false,
    Duration autoHideDelay = defaultDelay,
  }) : isAndroid = isAndroidOverride ?? Platform.isAndroid,
       _enabled = autoHideEnabled,
       _delay = _clampDelay(autoHideDelay);

  static const Duration defaultDelay = Duration(milliseconds: 3000);
  static const Duration minDelay = Duration(milliseconds: 1000);
  static const Duration maxDelay = Duration(milliseconds: 15000);

  static const List<Duration> delayPresets = [
    Duration(milliseconds: 1500),
    Duration(milliseconds: 2000),
    Duration(milliseconds: 3000),
    Duration(milliseconds: 5000),
    Duration(milliseconds: 8000),
    Duration(milliseconds: 10000),
  ];

  final bool isAndroid;

  bool _enabled;
  Duration _delay;
  bool _visible = true;
  bool _pointerInsideToolbar = false;
  bool _pinnedOpen = false;
  bool _menuOpen = false;
  bool _dialogOpen = false;
  bool _documentOpen = false;
  Timer? _hideTimer;

  bool get autoHideEnabled => _enabled;
  Duration get autoHideDelay => _delay;
  bool get visible => _visible;
  bool get pointerInsideToolbar => _pointerInsideToolbar;
  bool get isPinnedOpen => _pinnedOpen || _menuOpen || _dialogOpen;

  static Duration _clampDelay(Duration value) {
    final ms = value.inMilliseconds.clamp(
      minDelay.inMilliseconds,
      maxDelay.inMilliseconds,
    );
    return Duration(milliseconds: ms);
  }

  /// Applies persisted settings loaded from storage.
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

    if (_enabled) {
      if (_visible && _documentOpen) {
        _scheduleHide();
      }
    } else {
      _cancelTimer();
      _visible = true;
    }
    notifyListeners();
  }

  /// Called when a PDF document is opened in the reader.
  void onDocumentOpened() {
    _documentOpen = true;
    _visible = true;
    _pointerInsideToolbar = false;
    if (_enabled) {
      _scheduleHide();
    } else {
      _cancelTimer();
    }
    notifyListeners();
  }

  /// Called when the document is closed and the user returns to the library.
  void onDocumentClosed() {
    _documentOpen = false;
    _pointerInsideToolbar = false;
    _pinnedOpen = false;
    _visible = true;
    _cancelTimer();
    notifyListeners();
  }

  /// Prevents auto-hide while an interactive top overlay (e.g. search input or
  /// markup tool bar) is actively open.
  void setPinnedOpen(bool pinned) {
    if (_pinnedOpen == pinned) return;
    _pinnedOpen = pinned;
    _applyPinState();
  }

  /// Prevents auto-hide while a toolbar overflow/save popup menu overlay is open.
  void setMenuOpen(bool open) {
    if (_menuOpen == open) return;
    _menuOpen = open;
    _applyPinState();
  }

  /// Prevents auto-hide while Settings or auto-hide dialogs are open.
  void setDialogOpen(bool open) {
    if (_dialogOpen == open) return;
    _dialogOpen = open;
    _applyPinState();
  }

  void _applyPinState() {
    if (isPinnedOpen) {
      _cancelTimer();
      if (!_visible) {
        _visible = true;
        notifyListeners();
      }
    } else if (_enabled && _visible && _documentOpen) {
      _scheduleHide();
    }
  }

  /// Windows: called when the mouse enters any docked edge reveal strip or
  /// the toolbar itself.
  void onEdgeHoverEnter() => onTopEdgeMouseEnter();

  /// Windows: called when the mouse enters the top-edge reveal strip or toolbar.
  void onTopEdgeMouseEnter() {
    if (isAndroid || !_documentOpen) return;
    _pointerInsideToolbar = true;
    _cancelTimer();
    if (!_visible) {
      _visible = true;
      notifyListeners();
    }
  }

  /// Windows: called when the mouse leaves the top toolbar region.
  void onToolbarMouseExit() {
    if (isAndroid || !_documentOpen) return;
    _pointerInsideToolbar = false;
    if (_enabled && _visible && !isPinnedOpen) {
      _scheduleHide();
    }
  }

  /// Called when the user interacts with a toolbar control (keeps the toolbar
  /// alive and restarts the inactivity countdown).
  void onToolbarInteraction() {
    if (!_documentOpen) return;
    if (!_visible) {
      _visible = true;
      notifyListeners();
    }
    if (_enabled && !_pointerInsideToolbar && !isPinnedOpen) {
      _scheduleHide();
    }
  }

  /// Dedicated reveal/hide target tap (Android primary toggle; also available
  /// on Windows when manually hidden).
  void toggleManualVisibility() {
    if (!_documentOpen) return;
    if (_visible) {
      _cancelTimer();
      _visible = false;
    } else {
      _visible = true;
      if (_enabled && !_pointerInsideToolbar && !isPinnedOpen) {
        _scheduleHide();
      }
    }
    notifyListeners();
  }

  /// Explicitly reveals the toolbar (used by the dedicated top reveal target
  /// on Android or keyboard shortcuts that need toolbar feedback).
  void reveal() {
    if (!_documentOpen) return;
    final wasHidden = !_visible;
    _visible = true;
    if (_enabled && !_pointerInsideToolbar && !isPinnedOpen) {
      _scheduleHide();
    }
    if (wasHidden) notifyListeners();
  }

  /// Explicitly hides the toolbar.
  void hide() {
    if (!_documentOpen) return;
    _cancelTimer();
    if (_visible) {
      _visible = false;
      notifyListeners();
    }
  }

  void _scheduleHide() {
    _cancelTimer();
    if (!_enabled || !_documentOpen || isPinnedOpen) return;
    if (!isAndroid && _pointerInsideToolbar) return;
    _hideTimer = Timer(_delay, () {
      if (!_enabled || !_documentOpen || isPinnedOpen) return;
      if (!isAndroid && _pointerInsideToolbar) return;
      if (_visible) {
        _visible = false;
        notifyListeners();
      }
    });
  }

  void _cancelTimer() {
    _hideTimer?.cancel();
    _hideTimer = null;
  }

  @override
  void dispose() {
    _cancelTimer();
    super.dispose();
  }
}
