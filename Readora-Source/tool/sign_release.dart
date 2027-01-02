// ignore_for_file: avoid_print
// Signs SHA256SUMS.txt of a release, so that installed apps accept it as an update.
//   dart run tool/sign_release.dart new  <key file>                  makes a key, prints its public half
//   dart run tool/sign_release.dart sign <key file> <SHA256SUMS.txt> [public key]
// A ZIP beside SHA256SUMS.txt also gets a line for each file in it, so that installed apps can
// download only the files that changed.
// The public key is the one in lib/core/services/app_updater.dart unless given (for tests).
// Keep the key file private and backed up. Without it, installed apps can't update.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart' hide Hash;
import 'package:readora/book/book_files.dart';

const mark = 'signature ';

Future<SimpleKeyPair> pair(List<int> seed) =>
    Ed25519().newKeyPairFromSeed(seed);
Future<String> publicHalf(List<int> seed) async =>
    base64.encode((await (await pair(seed)).extractPublicKey()).bytes);

Future<void> main(List<String> args) async {
  if (args.length == 2 && args[0] == 'new') {
    final file = File(args[1]);
    if (file.existsSync())
      throw StateError('${file.path} exists already. It is not replaced.');
    final seed = await (await Ed25519().newKeyPair()).extractPrivateKeyBytes();
    file.writeAsStringSync(base64.encode(seed), flush: true);
    print(await publicHalf(seed));
  } else if (args.length >= 3 && args[0] == 'sign') {
    final seed = base64.decode(File(args[1]).readAsStringSync().trim());
    final source = File('lib/core/services/app_updater.dart')
        .readAsStringSync();
    final expected = args.length > 3
        ? args[3]
        : RegExp(r"kOfficialUpdateKey\s*=\s*'([^']+)'").firstMatch(source)![1];
    if (await publicHalf(seed) != expected) {
      throw StateError(
        'This key does not belong to the public key of the app.',
      );
    }
    final list = File(args[2]);
    final lines = list
        .readAsStringSync()
        .replaceAll('\r\n', '\n')
        .split('\n')
        .where((l) => l.isNotEmpty && !l.startsWith(mark))
        .toList();
    final zips = [
      for (final line in lines)
        if (line.endsWith('.zip') && !line.contains('.zip/'))
          line.substring(66),
    ];
    for (final name in zips) {
      final file = File('${list.absolute.parent.path}/$name');
      if (!file.existsSync()) {
        print('$name is not here, so the app will download all of it.');
        continue;
      }
      final part = PartFile(file.path);
      if ('${sha256.convert(file.readAsBytesSync())}  $name' !=
          lines.firstWhere((line) => line.endsWith('  $name'))) {
        throw StateError('$name is not the file in the list.');
      }
      lines.removeWhere((line) => line.contains('  $name/'));
      final zip = ZipBook(part);
      for (final inside in zip.names) {
        if (inside.endsWith('/')) continue;
        lines.add('${sha256.convert(zip.read(inside)!)}  $name/$inside');
      }
      part.close();
    }
    final body = '${lines.join('\n')}\n';
    final signature = await Ed25519().sign(
      utf8.encode(body),
      keyPair: await pair(seed),
    );
    list.writeAsStringSync(
      '$body$mark${base64.encode(signature.bytes)}\n',
      flush: true,
    );
    print('${lines.length} files signed');
  } else {
    stderr.writeln('See the first lines of tool/sign_release.dart.');
    exitCode = 2;
  }
}
