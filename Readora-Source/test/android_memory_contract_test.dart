import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readora/bookmarks/android_documents.dart';

/// Regression guards for the Android OutOfMemoryError fix.
///
/// The crash was `ByteArrayOutputStream.<init>` asking for 409,639,328 bytes
/// inside `MainActivity`'s `read` handler, because Kotlin's
/// `InputStream.readBytes()` preallocates the stream's `available()` size.
/// These tests fail if a whole-document allocation comes back.
File _find(String relative) {
  for (final prefix in ['', '../', '../../']) {
    final file = File('$prefix$relative');
    if (file.existsSync()) return file;
  }
  throw StateError(
    'Could not locate $relative from ${Directory.current.path}.',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.readora/saf');

  group('platform bridge stays streaming', () {
    test('Kotlin never reads a whole document into a byte array', () {
      final source = _find(
        'android/app/src/main/kotlin/app/readora/readora/MainActivity.kt',
      ).readAsStringSync();

      // The exact call that produced the 391 MiB allocation.
      expect(source, isNot(contains('readBytes(')));
      // Constructing one is the failure mode; the comment that mentions it is fine.
      expect(source, isNot(contains('ByteArrayOutputStream(')));
      expect(source, isNot(contains('ByteArray(stream.available')));
      // Bounded transfer buffer and a streamed copy are present instead.
      expect(source, contains('TRANSFER_BUFFER = 128 * 1024'));
      expect(source, contains('FileOutputStream(target)'));
      expect(source, contains('FileInputStream(staged)'));
      expect(source, contains('"materialize" ->'));
    });

    test('Dart never requests document bytes over the channel', () {
      final source = _find('lib/bookmarks/android_documents.dart')
          .readAsStringSync();
      expect(source, isNot(contains('Uint8List')));
      expect(source, isNot(contains("'bytes': bytes")));
      expect(source, contains("'materialize'"));
      expect(source, contains("'path': path"));
    });
  });

  group('materialize', () {
    late List<MethodCall> calls;

    setUp(() {
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'materialize') {
              return <String, dynamic>{
                'path':
                    '/data/user/0/app.readora/cache/readora-staging/doc-1.pdf',
                'digest': 'a' * 64,
                'length': 409639328,
              };
            }
            return true;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('returns a staged path, digest and length', () async {
      final staged = await const AndroidDocuments().materialize(
        Uri.parse('content://com.android.providers.media.documents/document/1'),
      );
      expect(staged.path, endsWith('doc-1.pdf'));
      expect(staged.digest, hasLength(64));
      expect(staged.length, 409639328);
      expect(calls.single.method, 'materialize');
    });

    test('rejects a provider that returns no payload', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);
      await expectLater(
        const AndroidDocuments().materialize(Uri.parse('content://x/1')),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('saves stream a file path', () {
    late MethodCall captured;

    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            captured = call;
            return <String, dynamic>{
              'uri': 'content://out/2',
              'name': 'Readora copy.pdf',
              'persisted': true,
              'digest': 'b' * 64,
            };
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('saveAs passes the staged path instead of bytes', () async {
      final result = await const AndroidDocuments().saveAs(
        source: Uri.parse('content://source/1'),
        sourceDigest: 'c' * 64,
        name: 'Book.pdf',
        path: '/cache/readora-staged-1.pdf',
      );
      final args = captured.arguments as Map<Object?, Object?>;
      expect(captured.method, 'saveAs');
      expect(args['path'], '/cache/readora-staged-1.pdf');
      expect(args.containsKey('bytes'), isFalse);
      expect(args['sourceDigest'], 'c' * 64);
      expect(result!.uri.toString(), 'content://out/2');
      expect(result.digest, 'b' * 64);
    });

    test('saveAs cancellation is reported as null', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (call) async => <String, dynamic>{'cancelled': true},
          );
      final result = await const AndroidDocuments().saveAs(
        source: Uri.parse('content://source/1'),
        sourceDigest: 'c' * 64,
        name: 'Book.pdf',
        path: '/cache/staged.pdf',
      );
      expect(result, isNull);
    });
  });
}
