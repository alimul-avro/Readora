import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_version.dart';

/// Remembers the last things that went wrong inside Readora, for a report that the person can
/// read and send. Nothing is sent from here.
class Problems {
  Problems._();

  static final Problems instance = Problems._();
  static const key = 'problems';
  static const _most = 12;

  final List<String> _all = [];
  Future<void> Function(String key, String value)? _write;
  Timer? _timer;

  bool get isEmpty => _all.isEmpty;

  /// Catches what nothing else catches.
  void watch() {
    final before = FlutterError.onError;
    FlutterError.onError = (details) {
      add(details.exception, details.stack);
      before?.call(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      add(error, stack);
      return false;
    };
  }

  /// Reads the problems of the last times.
  void attach(
    String? raw,
    Future<void> Function(String key, String value) write,
  ) {
    _write = write;
    try {
      if (jsonDecode(raw ?? '[]') case final List<Object?> old) {
        _all.insertAll(0, old.whereType<String>());
      }
    } on FormatException {
      // Starts again.
    }
    _shorten();
  }

  void add(Object error, [StackTrace? stack]) {
    final lines = '${stack ?? ''}'
        .split('\n')
        .where((line) => line.contains('package:readora'))
        .take(6)
        .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim());
    final text = [withoutPlaces('$error'), ...lines].join('\n  ');
    // The same problem often comes many times in a row.
    if (_all.isNotEmpty && _all.last.endsWith(text)) return;
    final now = DateTime.now().toIso8601String().substring(0, 16);
    _all.add('$now $text');
    _shorten();
    _save();
  }

  void clear() {
    _all.clear();
    _save();
  }

  void _shorten() {
    if (_all.length > _most) _all.removeRange(0, _all.length - _most);
  }

  void _save() {
    _timer ??= Timer(const Duration(seconds: 1), () {
      _timer = null;
      unawaited(_write?.call(key, jsonEncode(_all)).catchError((Object _) {}));
    });
  }

  /// Takes the names of files, folders and people out of [text].
  @visibleForTesting
  static String withoutPlaces(String text) {
    final short = text.length > 600 ? '${text.substring(0, 600)}…' : text;
    return short
        .replaceAll(
          RegExp(r'''(?:file|content)://[^\s'")]+''', caseSensitive: false),
          '<file>',
        )
        .replaceAll(
          RegExp(r'''[A-Za-z]:[\\/][^'"\n]*?(?=['"\n]|$|, |\) )'''),
          '<file>',
        )
        .replaceAll(
          RegExp(r'''/(?:data|storage|sdcard|home|Users)/[^'"\n,)]*'''),
          '<file>',
        );
  }

  /// The whole report.
  String report() => [
    'Readora $kAppVersion',
    '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    '${Platform.numberOfProcessors} processors',
    '',
    'What happened:',
    '',
    '',
    if (_all.isEmpty) 'No problems were recorded.' else 'Recorded problems:',
    ..._all,
  ].join('\n');
}
