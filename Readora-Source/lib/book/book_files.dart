import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'book.dart';

/// More than this is not read into the memory at once.
const _most = 120 << 20;

/// A file of which parts are read. Only for use outside the thread of the app.
class PartFile {
  PartFile(this.path) : _file = File(path).openSync() {
    length = _file.lengthSync();
  }

  final String path;
  final RandomAccessFile _file;
  late final int length;

  Uint8List read(int offset, int count) {
    if (offset < 0 || count < 0 || offset + count > length || count > _most) {
      throw const BookProblem('This book is damaged.');
    }
    _file.setPositionSync(offset);
    return _file.readSync(count);
  }

  Uint8List readAll() => read(0, length);

  void close() => _file.closeSync();
}

typedef ZipEntry = ({
  int header,
  int packed,
  int size,
  int method,
  bool locked,
});

/// Where the list of files is, from the last bytes of a ZIP. Null when it isn't one.
({int offset, int size})? findZipList(Uint8List tail) {
  final end = ByteData.sublistView(tail);
  for (var at = tail.length - 22; at >= 0; at--) {
    if (end.getUint32(at, Endian.little) != 0x06054b50) continue;
    return (
      offset: end.getUint32(at + 16, Endian.little),
      size: end.getUint32(at + 12, Endian.little),
    );
  }
  return null;
}

/// The files that the [list] of a ZIP names.
Map<String, ZipEntry> readZipList(Uint8List list) {
  final data = ByteData.sublistView(list);
  final result = <String, ZipEntry>{};
  for (var p = 0; p + 46 <= list.length;) {
    if (data.getUint32(p, Endian.little) != 0x02014b50) break;
    int short(int by) => data.getUint16(p + by, Endian.little);
    int long(int by) => data.getUint32(p + by, Endian.little);
    final nameEnd = p + 46 + short(28);
    if (nameEnd > list.length) break;
    final name = utf8
        .decode(
          Uint8List.sublistView(list, p + 46, nameEnd),
          allowMalformed: true,
        )
        .replaceAll('\\', '/');
    result[name] = (
      header: long(42),
      packed: long(20),
      size: long(24),
      method: short(10),
      locked: short(8) & 1 != 0,
    );
    p = nameEnd + short(30) + short(32);
  }
  return result;
}

/// The files in a ZIP, read one by one.
class ZipBook {
  ZipBook(this.file) {
    final tail = math.min(file.length, 65557);
    final list = findZipList(file.read(file.length - tail, tail));
    if (list == null) throw const BookProblem('This book is damaged.');
    _entries = readZipList(file.read(list.offset, list.size));
  }

  final PartFile file;
  late final Map<String, ZipEntry> _entries;
  late final Map<String, String> _byLower = {
    for (final name in _entries.keys) name.toLowerCase(): name,
  };

  Iterable<String> get names => _entries.keys;

  ZipEntry? _find(String name) =>
      _entries[name] ?? _entries[_byLower[name.toLowerCase()]];

  bool has(String name) => _find(name) != null;

  int _start(ZipEntry entry) {
    final head = ByteData.sublistView(file.read(entry.header, 30));
    return entry.header +
        30 +
        head.getUint16(26, Endian.little) +
        head.getUint16(28, Endian.little);
  }

  Uint8List? read(String name) {
    final entry = _find(name);
    if (entry == null) return null;
    if (entry.locked) {
      throw const BookProblem('This file has a password.');
    }
    final raw = file.read(_start(entry), entry.packed);
    return switch (entry.method) {
      0 => raw,
      8 => unpackZip(raw),
      _ => throw const BookProblem('This book is packed in an unknown way.'),
    };
  }

  String? text(String name) => switch (read(name)) {
    final bytes? => decodeText(bytes),
    null => null,
  };

  Picture? picture(String name) {
    final entry = _find(name);
    if (entry == null ||
        entry.locked ||
        entry.packed == 0 ||
        entry.method != 0 && entry.method != 8) {
      return null;
    }
    final start = _start(entry);
    final head = file.read(start, math.min(entry.packed, 48 << 10));
    final size = sizeOfPicture(
      entry.method == 0 ? head : _inflate(head, 256 << 10, partly: true),
    );
    return Picture.inFile(
      file.path,
      start,
      entry.packed,
      deflated: entry.method == 8,
      width: size?.$1,
      height: size?.$2,
    );
  }
}

/// Unpacks a whole file from a ZIP.
Uint8List unpackZip(Uint8List raw) => _inflate(raw, _most);

/// Unpacks [raw], up to [most] bytes. With [partly], [raw] may be only the beginning.
Uint8List _inflate(Uint8List raw, int most, {bool partly = false}) {
  final out = BytesBuilder(copy: false);
  final sink = ZLibDecoder(raw: true).startChunkedConversion(
    _Collector((chunk) {
      if (out.length + chunk.length > most && !partly) {
        throw const BookProblem('This book is too large.');
      }
      if (out.length < most) out.add(chunk);
    }),
  );
  sink.add(raw);
  if (!partly) sink.close();
  return out.takeBytes();
}

class _Collector implements Sink<List<int>> {
  _Collector(this.onAdd);

  final void Function(List<int> chunk) onAdd;

  @override
  void add(List<int> data) => onAdd(data);

  @override
  void close() {}
}

/// The names of the files in a TAR, with where they are.
Map<String, ({int offset, int length})> readTar(PartFile file) {
  final result = <String, ({int offset, int length})>{};
  for (var at = 0; at + 512 <= file.length;) {
    final head = file.read(at, 512);
    if (head[0] == 0) break;
    String field(int from, int length) {
      final part = head.sublist(from, from + length);
      final end = part.indexOf(0);
      return utf8.decode(
        end < 0 ? part : part.sublist(0, end),
        allowMalformed: true,
      );
    }

    final size = int.tryParse(field(124, 12).trim(), radix: 8) ?? 0;
    if (size < 0 || at + 512 + size > file.length) break;
    if (head[156] == 0x30 || head[156] == 0) {
      result[field(0, 100)] = (offset: at + 512, length: size);
    }
    at += 512 + (size + 511) ~/ 512 * 512;
  }
  return result;
}

Picture pictureAt(PartFile file, int offset, int length) {
  final size = sizeOfPicture(file.read(offset, math.min(length, 48 << 10)));
  return Picture.inFile(
    file.path,
    offset,
    length,
    width: size?.$1,
    height: size?.$2,
  );
}

/// Width and height from the beginning of a JPEG, PNG, GIF, WebP or BMP.
(int, int)? sizeOfPicture(Uint8List b) {
  if (b.length < 30) return null;
  final data = ByteData.sublistView(b);
  if (b[0] == 0x89 && b[1] == 0x50) {
    return (data.getUint32(16), data.getUint32(20));
  }
  if (b[0] == 0x47 && b[1] == 0x49) {
    return (data.getUint16(6, Endian.little), data.getUint16(8, Endian.little));
  }
  if (b[0] == 0x42 && b[1] == 0x4D) {
    return (
      data.getInt32(18, Endian.little).abs(),
      data.getInt32(22, Endian.little).abs(),
    );
  }
  if (b[0] == 0x52 && b[8] == 0x57 && b[12] == 0x56) {
    return switch (b[15]) {
      // VP8X
      0x58 => (
        1 + (b[24] | b[25] << 8 | b[26] << 16),
        1 + (b[27] | b[28] << 8 | b[29] << 16),
      ),
      // VP8L
      0x4C => (
        1 + (data.getUint32(21, Endian.little) & 0x3FFF),
        1 + (data.getUint32(21, Endian.little) >> 14 & 0x3FFF),
      ),
      _ => (
        data.getUint16(26, Endian.little) & 0x3FFF,
        data.getUint16(28, Endian.little) & 0x3FFF,
      ),
    };
  }
  if (b[0] == 0xFF && b[1] == 0xD8) {
    for (var at = 2; at + 9 < b.length;) {
      if (b[at] != 0xFF) return null;
      final mark = b[at + 1];
      if (mark == 0xFF) {
        at++;
        continue;
      }
      if (mark >= 0xC0 &&
          mark <= 0xCF &&
          mark != 0xC4 &&
          mark != 0xC8 &&
          mark != 0xCC) {
        return (data.getUint16(at + 7), data.getUint16(at + 5));
      }
      at += 2 + data.getUint16(at + 2);
    }
  }
  return null;
}

bool isPictureName(String name) => const {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'bmp',
}.contains(extensionOf(name));

const _from80 =
    '\u20AC\u0081\u201A\u0192\u201E\u2026\u2020\u2021\u02C6\u2030\u0160\u2039\u0152\u008D\u017D\u008F'
    '\u0090\u2018\u2019\u201C\u201D\u2022\u2013\u2014\u02DC\u2122\u0161\u203A\u0153\u009D\u017E\u0178';
const _cyrillicFrom80 =
    '\u0402\u0403\u201A\u0453\u201E\u2026\u2020\u2021\u20AC\u2030\u0409\u2039\u040A\u040C\u040B\u040F'
    '\u0452\u2018\u2019\u201C\u201D\u2022\u2013\u2014\u0098\u2122\u0459\u203A\u045A\u045C\u045B\u045F'
    '\u00A0\u040E\u045E\u0408\u00A4\u0490\u00A6\u00A7\u0401\u00A9\u0404\u00AB\u00AC\u00AD\u00AE\u0407'
    '\u00B0\u00B1\u0406\u0456\u0491\u00B5\u00B6\u00B7\u0451\u2116\u0454\u00BB\u0458\u0405\u0455\u0457';

/// Text in the old encoding of Windows for Western Europe, or for Cyrillic.
String decodeWindows(List<int> bytes, {bool cyrillic = false}) =>
    String.fromCharCodes([
      for (final byte in bytes)
        if (byte < 0x80)
          byte
        else if (cyrillic)
          byte >= 0xC0
              ? byte - 0xC0 + 0x410
              : _cyrillicFrom80.codeUnitAt(byte - 0x80)
        else if (byte < 0xA0)
          _from80.codeUnitAt(byte - 0x80)
        else
          byte,
    ]);

final _encoding = RegExp(
  r'''(?:encoding|charset)\s*=\s*["']?([\w-]+)''',
  caseSensitive: false,
);

/// Turns the bytes of a file into text, in the encoding it names or seems to have.
String decodeText(Uint8List bytes) {
  if (bytes.length > 1) {
    final little = bytes[0] == 0xFF && bytes[1] == 0xFE;
    if (little || bytes[0] == 0xFE && bytes[1] == 0xFF) {
      final data = ByteData.sublistView(bytes);
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2)
          data.getUint16(i, little ? Endian.little : Endian.big),
      ]);
    }
  }
  final head = latin1.decode(bytes.sublist(0, math.min(bytes.length, 1024)));
  final named = _encoding.firstMatch(head)?.group(1)?.toLowerCase();
  if (named != null && named.contains('1251')) {
    return decodeWindows(bytes, cyrillic: true);
  }
  try {
    final text = utf8.decode(bytes);
    return text.startsWith('\uFEFF') ? text.substring(1) : text;
  } on FormatException {
    // Only a little that is wrong doesn't make it another encoding.
    final text = utf8.decode(bytes, allowMalformed: true);
    final wrong = '\uFFFD'.allMatches(text).length;
    final more = bytes.where((byte) => byte >= 0x80).length;
    return wrong * 10 < more ? text : decodeWindows(bytes);
  }
}

/// Puts `2.jpg` before `10.jpg`.
int naturalOrder(String a, String b) {
  final parts = RegExp(r'\d+|\D+');
  final left = [for (final m in parts.allMatches(a.toLowerCase())) m[0]!];
  final right = [for (final m in parts.allMatches(b.toLowerCase())) m[0]!];
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = BigInt.tryParse(left[i]), y = BigInt.tryParse(right[i]);
    final order = x != null && y != null
        ? x.compareTo(y)
        : left[i].compareTo(right[i]);
    if (order != 0) return order;
  }
  return left.length.compareTo(right.length);
}
