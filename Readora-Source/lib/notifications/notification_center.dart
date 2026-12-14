import 'dart:async';

import 'package:flutter/foundation.dart';

/// Semantic severity/category for Readora's dynamic floating notification capsule.
enum ReadoraNotificationKind { info, success, warning, error, progress }

/// One in-app notification event managed by [NotificationCenter].
class ReadoraNotification {
  ReadoraNotification({
    required this.id,
    required this.kind,
    required this.message,
    this.title,
    this.actionLabel,
    this.onAction,
    this.duration,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  final String id;
  final ReadoraNotificationKind kind;
  final String? title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration? duration;
  final DateTime timestamp;

  int get priority => switch (kind) {
    ReadoraNotificationKind.error => 4,
    ReadoraNotificationKind.warning => 3,
    ReadoraNotificationKind.progress => 2,
    ReadoraNotificationKind.success => 1,
    ReadoraNotificationKind.info => 0,
  };
}

/// Priority-aware in-app notification queue and history store powering
/// Readora's floating Liquid Glass notification capsule.
class NotificationCenter extends ChangeNotifier {
  NotificationCenter({this.enabled = true});

  static const int maxHistory = 50;

  bool enabled;
  ReadoraNotification? _active;
  final List<ReadoraNotification> _queue = <ReadoraNotification>[];
  final List<ReadoraNotification> _history = <ReadoraNotification>[];
  Timer? _autoDismissTimer;
  int _seq = 0;

  ReadoraNotification? get active => _active;
  List<ReadoraNotification> get history =>
      List<ReadoraNotification>.unmodifiable(_history);
  int get historyCount => _history.length;

  void setEnabled(bool value) {
    if (enabled == value) return;
    enabled = value;
    if (!enabled) {
      _autoDismissTimer?.cancel();
      _active = null;
      _queue.clear();
    }
    notifyListeners();
  }

  /// Publishes a notification. Errors and warnings are always shown even when
  /// routine notifications are muted, and never get hidden behind info toasts.
  String notify({
    required String message,
    String? title,
    ReadoraNotificationKind kind = ReadoraNotificationKind.info,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return '';
    final item = ReadoraNotification(
      id: 'n-${++_seq}',
      kind: kind,
      title: title,
      message: trimmed,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );

    // Record in history (newest first, bounded).
    if (kind != ReadoraNotificationKind.progress) {
      _history.insert(0, item);
      if (_history.length > maxHistory) {
        _history.removeRange(maxHistory, _history.length);
      }
    }

    if (!enabled &&
        kind != ReadoraNotificationKind.error &&
        kind != ReadoraNotificationKind.warning) {
      notifyListeners();
      return item.id;
    }

    final current = _active;
    if (current == null) {
      _present(item);
    } else if (item.priority >= current.priority ||
        current.kind == ReadoraNotificationKind.progress) {
      if (current.kind == ReadoraNotificationKind.error &&
          item.kind != ReadoraNotificationKind.error) {
        // Never hide an active error behind a non-error notification.
        _queue.add(item);
      } else {
        _present(item);
      }
    } else {
      _queue.add(item);
    }
    notifyListeners();
    return item.id;
  }

  /// Dismisses the currently visible capsule and advances the queue.
  void dismissActive() {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    if (_queue.isNotEmpty) {
      _queue.sort((a, b) => b.priority.compareTo(a.priority));
      _present(_queue.removeAt(0));
    } else {
      _active = null;
    }
    notifyListeners();
  }

  /// Dismisses a specific notification by ID (useful for closing progress states).
  void dismissById(String id) {
    if (_active?.id == id) {
      dismissActive();
      return;
    }
    _queue.removeWhere((e) => e.id == id);
    notifyListeners();
  }

  void removeHistoryItem(String id) {
    _history.removeWhere((e) => e.id == id);
    notifyListeners();
  }

  void clearHistory() {
    _history.clear();
    notifyListeners();
  }

  void _present(ReadoraNotification item) {
    _active = item;
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;

    if (item.kind == ReadoraNotificationKind.progress) {
      return; // Progress capsules stay until updated or dismissed.
    }
    final delay =
        item.duration ??
        switch (item.kind) {
          ReadoraNotificationKind.error => const Duration(seconds: 6),
          ReadoraNotificationKind.warning => const Duration(seconds: 5),
          _ => const Duration(seconds: 3, milliseconds: 500),
        };
    _autoDismissTimer = Timer(delay, dismissActive);
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    super.dispose();
  }
}
