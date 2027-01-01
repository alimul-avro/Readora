import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'book.dart';
import 'book_files.dart';
import 'book_markup.dart';

/// Reads MOBI, AZW, AZW3 and PalmDOC books without protection.
Book readMobi(PartFile file) {
  final head = ByteData.sublistView(file.read(0, 78));
  final count = head.getUint16(76);
  final list = ByteData.sublistView(file.read(78, count * 8));
  final starts = [
    for (var i = 0; i < count; i++) list.getUint32(i * 8),
    file.length,
  ];
  if (count == 0) throw const BookProblem('This book is damaged.');
  Uint8List record(int index) =>
      file.read(starts[index], starts[index + 1] - starts[index]);

  final first = record(0);
  final info = ByteData.sublistView(first);
  final packing = info.getUint16(0);
  final textRecords = math.min(info.getUint16(8), count - 1);
  if (info.getUint16(12) != 0) throw BookProblem.protected;

  final mobi =
      first.length > 132 && latin1.decode(first.sublist(16, 20)) == 'MOBI';
  final headerLength = mobi ? info.getUint32(20) : 0;
  int field(int at, [int missing = 0]) =>
      mobi && at + 4 <= 16 + headerLength && at + 4 <= first.length
      ? info.getUint32(at)
      : missing;
  final unicode = field(28, 1252) == 65001;
  final version = field(36);
  final firstPicture = field(108, count);
  final extra = headerLength >= 0xE4 && first.length >= 244
      ? info.getUint16(242)
      : 0;
  String decode(List<int> bytes) =>
      unicode ? utf8.decode(bytes, allowMalformed: true) : decodeWindows(bytes);

  var title = decode(
    first.sublist(
      math.min(field(84), first.length),
      math.min(field(84) + field(88), first.length),
    ),
  );
  var author = '';
  int? coverAt;
  final more = 16 + headerLength;
  if (field(128) & 0x40 != 0 &&
      more + 12 < first.length &&
      latin1.decode(first.sublist(more, more + 4)) == 'EXTH') {
    var at = more + 12;
    for (
      var i = info.getUint32(more + 8);
      i > 0 && at + 8 <= first.length;
      i--
    ) {
      final kind = info.getUint32(at), length = info.getUint32(at + 4);
      if (length < 8 || at + length > first.length) break;
      final value = first.sublist(at + 8, at + length);
      switch (kind) {
        case 100:
          author = author.isEmpty ? decode(value) : '$author, ${decode(value)}';
        case 503:
          title = decode(value);
        case 201 when value.length == 4:
          coverAt = ByteData.sublistView(value).getUint32(0);
      }
      at += length;
    }
  }

  final Uint8List Function(Uint8List) unpack = switch (packing) {
    1 => (data) => data,
    2 => unpackPalm,
    17480 => () {
      final at = field(112), number = field(116);
      if (at <= 0 || number < 2 || at + number > count) {
        throw const BookProblem('This book is damaged.');
      }
      return HuffReader(record(at), [
        for (var i = 1; i < number; i++) record(at + i),
      ]).unpack;
    }(),
    _ => throw const BookProblem('This book is packed in an unknown way.'),
  };
  final out = BytesBuilder(copy: false);
  for (var i = 1; i <= textRecords; i++) {
    final data = record(i);
    out.add(unpack(Uint8List.sublistView(data, 0, _withoutTail(data, extra))));
  }
  var raw = out.takeBytes();

  // In the newer format, styles and drawings come after the text.
  if (version == 8) {
    final parts = field(192);
    if (parts > 0 && parts < count) {
      final map = record(parts);
      if (map.length >= 20 && latin1.decode(map.sublist(0, 4)) == 'FDST') {
        final end = ByteData.sublistView(map).getUint32(16);
        if (end > 0 && end < raw.length) {
          raw = Uint8List.sublistView(raw, 0, end);
        }
      }
    }
  }

  Picture? picture(int index) {
    final at = firstPicture + index;
    if (index < 0 || at >= count) return null;
    final length = starts[at + 1] - starts[at];
    if (length < 30) return null;
    final result = pictureAt(file, starts[at], length);
    return result.width == null ? null : result;
  }

  final cover = coverAt == null ? null : picture(coverAt);
  final writer = BookWriter();
  if (!mobi) {
    for (final line in decode(raw).split('\n')) {
      writer
        ..add(line)
        ..end();
    }
  } else {
    writeHtml(
      decode(version == 8 ? raw : _withTargets(raw)),
      writer,
      pictureOf: (attributes) {
        if (int.tryParse(attributes['recindex'] ?? '') case final index?) {
          return picture(index - 1);
        }
        final embedded = RegExp(r'kindle:embed:([0-9A-Va-v]+)')
            .firstMatch(attributes['src'] ?? attributes['href'] ?? '');
        return embedded == null
            ? null
            : picture(int.parse(embedded[1]!, radix: 32) - 1);
      },
    );
  }
  return Book(
    title: title.trim(),
    author: author.trim(),
    blocks: writer.blocks,
    contents: writer.contents(),
    anchors: writer.anchors,
    cover:
        cover ??
        writer.blocks
            .take(6)
            .map((block) => block.picture)
            .nonNulls
            .firstOrNull,
  );
}

/// Links in the older format name a place in the text by its number of bytes. This marks each.
Uint8List _withTargets(Uint8List raw) {
  final places = {
    for (final match in RegExp(
      '''filepos=["']?(\\d+)''',
      caseSensitive: false,
    ).allMatches(latin1.decode(raw)))
      int.parse(match[1]!),
  }.where((at) => at > 0 && at < raw.length).toList()..sort();
  final out = BytesBuilder(copy: false);
  var last = 0;
  for (final place in places) {
    out
      ..add(Uint8List.sublistView(raw, last, place))
      ..add(latin1.encode('<a id="filepos$place"></a>'));
    last = place;
  }
  out.add(Uint8List.sublistView(raw, last));
  return out.takeBytes();
}

/// The length of a record without what other programs put behind its text.
int _withoutTail(Uint8List data, int flags) {
  var length = data.length;
  for (var rest = flags >> 1; rest != 0 && length > 0; rest >>= 1) {
    if (rest & 1 == 0) continue;
    var size = 0, shift = 0;
    for (var at = length - 1; at >= 0; at--) {
      size |= (data[at] & 0x7F) << shift;
      shift += 7;
      if (data[at] & 0x80 != 0 || shift >= 28) break;
    }
    length -= size;
  }
  if (flags & 1 != 0 && length > 0) length -= (data[length - 1] & 3) + 1;
  return math.max(0, length);
}

Uint8List unpackPalm(Uint8List data) {
  final out = <int>[];
  for (var i = 0; i < data.length;) {
    final c = data[i++];
    if (c >= 1 && c <= 8) {
      for (var n = 0; n < c && i < data.length; n++) {
        out.add(data[i++]);
      }
    } else if (c < 0x80) {
      out.add(c);
    } else if (c >= 0xC0) {
      out
        ..add(0x20)
        ..add(c ^ 0x80);
    } else {
      if (i >= data.length) break;
      final both = c << 8 | data[i++];
      final back = both >> 3 & 0x7FF;
      if (back == 0 || back > out.length) break;
      for (var n = (both & 7) + 3; n > 0; n--) {
        out.add(out[out.length - back]);
      }
    }
  }
  return Uint8List.fromList(out);
}

/// The stronger packing of some MOBI books.
class HuffReader {
  HuffReader(Uint8List table, List<Uint8List> dictionaries) {
    final data = ByteData.sublistView(table);
    final one = data.getUint32(8), two = data.getUint32(12);
    for (var i = 0; i < 256; i++) {
      final value = data.getUint32(one + i * 4);
      final length = value & 0x1F;
      _short.add((
        length,
        value & 0x80 != 0,
        (((value >> 8) + 1) << (32 - length)) - 1,
      ));
    }
    for (var i = 0; i < 32; i++) {
      final length = i + 1;
      _least.add(data.getUint32(two + i * 8) << (32 - length));
      _greatest.add(
        ((data.getUint32(two + i * 8 + 4) + 1) << (32 - length)) - 1,
      );
    }
    for (final part in dictionaries) {
      final data = ByteData.sublistView(part);
      final all = data.getUint32(8), bits = data.getUint32(12);
      final number = math.min(1 << bits, all - _phrases.length);
      for (var i = 0; i < number; i++) {
        final at = 16 + data.getUint16(16 + i * 2);
        final length = data.getUint16(at);
        _phrases.add((
          Uint8List.sublistView(part, at + 2, at + 2 + (length & 0x7FFF)),
          length & 0x8000 != 0,
        ));
      }
    }
  }

  final List<(int, bool, int)> _short = [];
  final List<int> _least = [0], _greatest = [0];
  final List<(Uint8List, bool)> _phrases = [];

  Uint8List unpack(Uint8List packed) => _unpack(packed, 0);

  Uint8List _unpack(Uint8List packed, int depth) {
    if (depth > 30) throw const BookProblem('This book is damaged.');
    final padded = Uint8List(packed.length + 16)..setAll(0, packed);
    final data = ByteData.sublistView(padded);
    final out = BytesBuilder();
    var left = packed.length * 8, at = 0;
    while (true) {
      // The next 32 bits.
      final byte = at >> 3;
      if (byte + 8 > padded.length) break;
      final code = (data.getUint64(byte) >>> (32 - (at & 7))) & 0xFFFFFFFF;
      var (length, whole, greatest) = _short[code >> 24];
      if (!whole) {
        while (length < 32 && code < _least[length]) {
          length++;
        }
        greatest = _greatest[length];
      }
      if (length == 0) throw const BookProblem('This book is damaged.');
      at += length;
      left -= length;
      if (left < 0) break;
      final index = (greatest - code) >> (32 - length);
      if (index < 0 || index >= _phrases.length) {
        throw const BookProblem('This book is damaged.');
      }
      var (phrase, ready) = _phrases[index];
      if (!ready) {
        phrase = _unpack(phrase, depth + 1);
        _phrases[index] = (phrase, true);
      }
      out.add(phrase);
    }
    return out.takeBytes();
  }
}
