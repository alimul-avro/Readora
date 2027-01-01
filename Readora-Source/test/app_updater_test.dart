import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' hide Hash;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readora/core/services/app_updater.dart';
import 'package:readora/core/services/update_config.dart';
import 'package:readora/core/services/update_widgets.dart';
import 'package:readora/ui/brand.dart';

void main() {
  final seed = List.generate(32, (i) => i), stranger = List.filled(32, 9);
  final bytes = utf8.encode('the new app');
  final name = UpdateSource.fileName('2.0.0', android: false);
  late String key, base;
  late Directory dir;
  late HttpServer server;
  late Map<String, Object> pages;
  final ranges = <String>[];

  Future<String> signed(String body, List<int> by) async {
    final pair = await Ed25519().newKeyPairFromSeed(by);
    final s = await Ed25519().sign(utf8.encode(body), keyPair: pair);
    return '${body}signature ${base64.encode(s.bytes)}\n';
  }

  Map<String, Object> release(String tag, {bool pre = false}) => {
    'tag_name': tag,
    'prerelease': pre,
    'body': 'Better charts.',
    'assets': [
      for (final n in [name, UpdateSource.sumsName])
        {'name': n, 'browser_download_url': '$base/$n'},
    ],
  };

  UpdateSource source({String current = '1.0.0'}) =>
      UpdateSource(source: '$base/latest', publicKey: key, current: current);

  Matcher fails(UpdateProblem p) =>
      throwsA(isA<UpdateError>().having((e) => e.problem, 'problem', p));

  setUp(() async {
    // The test binding blocks the network, and these tests have their own server.
    HttpOverrides.global = null;
    final pair = await Ed25519().newKeyPairFromSeed(seed);
    key = base64.encode((await pair.extractPublicKey()).bytes);
    dir = Directory.systemTemp.createTempSync('updater');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    pages = {
      'latest': release('v2.0.0'),
      name: bytes,
      UpdateSource.sumsName: await signed(
        '${sha256.convert(bytes)}  $name\n',
        seed,
      ),
    };
    server.listen((r) {
      final page = pages[r.uri.pathSegments.last];
      switch (page) {
        case null:
          r.response.statusCode = 404;
        case final List<int> b when r.headers.value('range') != null:
          final range = r.headers.value('range')!.substring(6).split('-');
          ranges.add(range.join('-'));
          final from = range[0].isEmpty
              ? (b.length - int.parse(range[1])).clamp(0, b.length)
              : int.parse(range[0]);
          final to = range[0].isEmpty
              ? b.length
              : (int.parse(range[1]) + 1).clamp(from, b.length);
          r.response
            ..statusCode = 206
            ..add(b.sublist(from, to));
        case final List<int> b:
          r.response.add(b);
        case final String s:
          r.response.write(s);
        default:
          r.response.write(jsonEncode(page));
      }
      r.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });

  test('compares versions', () {
    expect(isNewerVersion('1.10.0', '1.9.9'), isTrue);
    expect(isNewerVersion('1.1.0', '1.1.0'), isFalse);
    expect(isNewerVersion('1.0.9', '1.1.0'), isFalse);
    expect(isNewerVersion('2.0.0-beta', '1.1.0'), isFalse);
    expect(isNewerVersion('../2', '1.1.0'), isFalse);
  });

  test('downloads only the files that changed', () async {
    // A ZIP with files that are only put in, not packed.
    final parts = {
      'same.dll': utf8.encode('same ' * 50),
      'data/app.so': utf8.encode('new code'),
    };
    final out = BytesBuilder(), list = BytesBuilder();
    List<int> numbers(List<(int, int)> values) => [
      for (final (value, size) in values)
        for (var i = 0; i < size; i++) value >> (8 * i) & 0xFF,
    ];
    parts.forEach((name, data) {
      final common = [
        (20, 2), (0, 2), (0, 2), (0, 4), (0, 4), //
        (data.length, 4), (data.length, 4), (name.length, 2), (0, 2),
      ];
      list
        ..add(numbers([(0x02014b50, 4), (20, 2), ...common]))
        ..add(numbers([(0, 2), (0, 2), (0, 2), (0, 4), (out.length, 4)]))
        ..add(utf8.encode(name));
      out
        ..add(numbers([(0x04034b50, 4), ...common]))
        ..add(utf8.encode(name))
        ..add(data);
    });
    final start = out.length, size = list.length;
    out
      ..add(list.takeBytes())
      ..add(numbers([(0x06054b50, 4), (0, 8), (size, 4), (start, 4), (0, 2)]));
    final zip = out.takeBytes();
    pages[name] = zip;
    Future<void> sign(String code) async =>
        pages[UpdateSource.sumsName] = await signed(
          '${sha256.convert(zip)}  $name\n'
          '${sha256.convert(parts['same.dll']!)}  $name/same.dll\n'
          '${sha256.convert(utf8.encode(code))}  $name/data/app.so\n',
          seed,
        );
    await sign('new code');
    final installed = Directory('${dir.path}/app')..createSync();
    File('${installed.path}/same.dll').writeAsBytesSync(parts['same.dll']!);
    final folder = Directory('${dir.path}/download');
    final found = (await source().check(android: false))!;
    expect(found.files, hasLength(2));
    ranges.clear();
    final path = await source().downloadParts(
      found,
      folder,
      installed: installed,
    );
    expect(File('$path/data/app.so').readAsStringSync(), 'new code');
    expect(File('$path/same.dll').readAsBytesSync(), parts['same.dll']);
    expect(ranges, hasLength(3));

    // A file that isn't the signed one is never used.
    await sign('other');
    final other = (await source().check(android: false))!;
    expect(
      await source().downloadParts(other, folder, installed: installed),
      isNull,
    );
  });

  test('finds and downloads a new version', () async {
    final found = (await source().check(android: false))!;
    expect(found.version, '2.0.0');
    expect(found.notes, 'Better charts.');
    final folder = Directory('${dir.path}/d');
    final file = await source().download(found, folder);
    expect(file.readAsBytesSync(), bytes);
    // A finished download is used again.
    pages.remove(name);
    expect((await source().download(found, folder)).path, file.path);
  });

  test(
    'ignores the same version, test versions and a missing release',
    () async {
      expect(await source(current: '2.0.0').check(android: false), isNull);
      pages['latest'] = release('v2.0.0', pre: true);
      expect(await source().check(android: false), isNull);
      pages.remove('latest');
      expect(await source().check(android: false), isNull);
    },
  );

  test('refuses what the project did not sign', () async {
    final sums = '${sha256.convert(bytes)}  $name\n';
    pages[UpdateSource.sumsName] = sums;
    await expectLater(
      source().check(android: false),
      fails(UpdateProblem.unsigned),
    );
    pages[UpdateSource.sumsName] = await signed(sums, stranger);
    await expectLater(
      source().check(android: false),
      fails(UpdateProblem.unsigned),
    );
    pages[UpdateSource.sumsName] =
        '${'0' * 64}  $name\n${await signed(sums, seed)}';
    await expectLater(
      source().check(android: false),
      fails(UpdateProblem.unsigned),
    );
  });

  test('refuses a changed download and a release without this file', () async {
    final found = (await source().check(android: false))!;
    pages[name] = utf8.encode('something else');
    await expectLater(
      source().download(found, Directory('${dir.path}/d')),
      fails(UpdateProblem.damaged),
    );
    expect(Directory('${dir.path}/d').listSync(), isEmpty);
    await expectLater(
      source().check(android: true),
      fails(UpdateProblem.incomplete),
    );
  });

  test('says so when GitHub cannot be reached', () async {
    await server.close(force: true);
    await expectLater(
      source().check(android: false),
      fails(UpdateProblem.offline),
    );
  });

  test('makes no connection until the person allows it', () async {
    var visits = 0;
    final watched = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    watched.listen((r) {
      visits++;
      r.response.statusCode = 404;
      r.response.close();
    });
    final u = AppUpdater(
      source: UpdateSource(source: 'http://127.0.0.1:${watched.port}/latest'),
      folder: () async => dir,
    );
    expect(u.internet, isNull);
    await u.check();
    await u.setAuto(true);
    await u.setInternet(false);
    await u.check();
    expect(visits, 0);
    await u.setInternet(true);
    expect(visits, 1);
    await watched.close(force: true);
  });

  test('the switch is on at first and is remembered', () async {
    final u = AppUpdater(
      source: source(current: '2.0.0'),
      folder: () async => dir,
    );
    expect(u.auto, isTrue);
    await u.setAuto(false);
    await u.setInternet(true);
    final again = AppUpdater(
      source: source(current: '2.0.0'),
      folder: () async => dir,
    );
    await again.check();
    expect(again.step, UpdateStep.current);
    expect(again.auto, isFalse);
  });

  testWidgets('settings show the switch and the button', (tester) async {
    final u = AppUpdater(
      source: source(current: '2.0.0'),
      folder: () async => dir,
    );
    for (final bengali in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: Brand.light().copyWith(platform: TargetPlatform.windows),
          home: Scaffold(
            body: UpdateSettings(updater: u, bengali: bengali),
          ),
        ),
      );
      final t = UpdateTexts(bengali: bengali);
      expect(find.text(t.check), findsOneWidget);
      // Nothing goes online before the person turns it on.
      expect(find.text(t.turnOn), findsOneWidget);
      expect(
        tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNull,
      );
    }
    Future<void> press() async {
      await tester.runAsync(() async {
        await tester.tap(find.byType(OutlinedButton));
        do {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        } while (u.step == UpdateStep.checking);
      });
      await tester.pump();
    }

    const t = UpdateTexts(bengali: true);
    await tester.runAsync(() async {
      await u.setAuto(false);
      await u.setInternet(true);
    });
    await tester.pump();
    await press();
    expect(find.text(t.current), findsOneWidget);
    await tester.runAsync(() => server.close(force: true));
    await press();
    expect(find.text(t.problem(UpdateProblem.offline)), findsOneWidget);
    expect(find.text(t.open), findsOneWidget);
  });

  test('file names keep what older versions look for', () {
    expect(name, '$kUpdateApp-v2.0.0-win64-portable.zip');
    expect(
      UpdateSource.fileName('2.0.0', android: true),
      '$kUpdateApp-v2.0.0-android.apk',
    );
  });
}
