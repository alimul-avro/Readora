import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Compares the Dart bridge with the Kotlin handler so a renamed channel or
/// method cannot silently break Android builds that this host cannot compile.
File _find(String relative) {
  for (final prefix in ['', '../', '../../']) {
    final file = File('$prefix$relative');
    if (file.existsSync()) return file;
  }
  throw StateError(
    'Could not locate $relative from ${Directory.current.path}.',
  );
}

Set<String> _dartMethods(String source) {
  final pattern = RegExp(r"_channel\.invoke\w*(?:<[^>]*>)?\(\s*'([a-zA-Z]+)'");
  return pattern.allMatches(source).map((m) => m.group(1)!).toSet();
}

Set<String> _kotlinMethods(String source) {
  final pattern = RegExp(r'"([a-zA-Z]+)"\s*->');
  return pattern.allMatches(source).map((m) => m.group(1)!).toSet();
}

String _channelName(String source) {
  final match = RegExp(r'MethodChannel\([^,]*,\s*"([^"]+)"').firstMatch(source);
  if (match == null) throw StateError('No Kotlin MethodChannel found.');
  return match.group(1)!;
}

void main() {
  test('Android method channel and method names match the Kotlin handler', () {
    final dart = _find('lib/bookmarks/android_documents.dart')
        .readAsStringSync();
    final kotlin = _find(
      'android/app/src/main/kotlin/app/readora/readora/MainActivity.kt',
    ).readAsStringSync();

    expect(_channelName(kotlin), 'app.readora/saf');
    expect(dart, contains("MethodChannel('app.readora/saf')"));

    final dartMethods = _dartMethods(dart);
    final kotlinMethods = _kotlinMethods(kotlin);
    expect(dartMethods, isNotEmpty);
    expect(
      kotlinMethods,
      containsAll(dartMethods),
      reason: 'Every Dart call must have a Kotlin branch.',
    );
    // Save As and open must expose cancellation explicitly.
    expect(kotlin, contains('"cancelled" to true'));
    // The source must never be the write target.
    expect(kotlin, contains('ensureNotSource'));
    expect(kotlin, contains('ACTION_CREATE_DOCUMENT'));
    expect(kotlin, contains('ACTION_OPEN_DOCUMENT'));
  });
}
