import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../book/book_files.dart';

/// Puts a new version together in [to] from the files of the one in [installed], and downloads
/// only the others out of the ZIP at [url]. [files] are the signed SHA-256 sums by path, and
/// every file is checked against them. False when it doesn't work out, and then the whole ZIP
/// has to be downloaded.
Future<bool> fetchUpdateParts({
  required Uri url,
  required Map<String, String> files,
  required Directory installed,
  required Directory to,
  String agent = 'Updater',
  void Function(double part)? onProgress,
}) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 30)
    ..userAgent = agent;
  try {
    if (files.isEmpty || files.keys.any((name) => !_isPlain(name))) {
      return false;
    }
    String path(Directory folder, String name) =>
        [folder.path, ...name.split('/')].join(Platform.pathSeparator);
    Future<bool> isRight(File file, String hash) async =>
        await file.exists() &&
        '${await sha256.bind(file.openRead()).first}' == hash;

    await to.create(recursive: true);
    // Nothing that isn't signed may stay there.
    final wanted = {
      for (final name in files.keys) path(to, name).toLowerCase(),
    };
    await for (final old in to.list(recursive: true, followLinks: false)) {
      if (old is! Directory && !wanted.contains(old.path.toLowerCase())) {
        await old.delete();
      }
    }
    final missing = <String>[];
    for (final MapEntry(key: name, value: hash) in files.entries) {
      final target = File(path(to, name));
      if (await isRight(target, hash)) continue;
      await target.parent.create(recursive: true);
      final own = File(path(installed, name));
      if (await isRight(own, hash)) {
        await own.copy(target.path);
      } else {
        missing.add(name);
      }
    }
    if (missing.isEmpty) return true;

    final tail = await _part(client, url, 'bytes=-65557');
    final place = findZipList(tail);
    if (place == null) return false;
    final entries = readZipList(
      await _part(
        client,
        url,
        'bytes=${place.offset}-${place.offset + place.size - 1}',
      ),
    );
    var all = 0, done = 0;
    for (final name in missing) {
      final entry = entries[name];
      if (entry == null || entry.locked) return false;
      all += entry.packed;
    }
    for (final name in missing) {
      final entry = entries[name]!;
      // The name comes again before the file, with something more that the list doesn't tell.
      final raw = await _part(
        client,
        url,
        'bytes=${entry.header}-${entry.header + 30 + entry.packed + 2048}',
      );
      final head = ByteData.sublistView(raw);
      final start =
          30 +
          head.getUint16(26, Endian.little) +
          head.getUint16(28, Endian.little);
      final packed = Uint8List.sublistView(raw, start, start + entry.packed);
      final bytes = entry.method == 0 ? packed : unpackZip(packed);
      if ('${sha256.convert(bytes)}' != files[name]) return false;
      await File(path(to, name)).writeAsBytes(bytes, flush: true);
      done += entry.packed;
      onProgress?.call(done / math.max(1, all));
    }
    return true;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

/// Whether [name] stays inside the folder that it is put in.
bool _isPlain(String name) =>
    !name.startsWith('/') &&
    !name.contains(RegExp(r'[\\:*?"<>|\x00-\x1F]')) &&
    name.split('/').every((part) => part.isNotEmpty && !part.endsWith('.'));

Future<Uint8List> _part(HttpClient client, Uri url, String range) async {
  const wait = Duration(seconds: 30);
  final request = await client.getUrl(url).timeout(wait);
  request.headers.set(HttpHeaders.rangeHeader, range);
  final response = await request.close().timeout(wait);
  if (response.statusCode != HttpStatus.partialContent) {
    throw const HttpException('The server sends only whole files.');
  }
  final out = BytesBuilder(copy: false);
  await for (final bytes in response.timeout(wait)) {
    out.add(bytes);
  }
  return out.takeBytes();
}
