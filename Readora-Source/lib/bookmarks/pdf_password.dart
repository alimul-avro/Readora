import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pdf_cos/pdf_cos.dart';
import 'package:pdf_document/pdf_document.dart';

import 'mapped_file.dart';
import 'outline_change.dart';
import 'pdf_append.dart';

/// Writes the PDF at [source] to the new file [target] so that it opens with [password], or
/// without one when that is empty. [oldPassword] opens it now.
///
/// The encryption is AES-256 as in PDF 2.0, which current readers know. Every object is written
/// again, so nothing readable is left of the PDF, and compared with the source afterwards.
Future<void> changePassword(
  String source,
  String target, {
  String oldPassword = '',
  String password = '',
}) => Isolate.run(
  () => changePasswordSync(
    source,
    target,
    oldPassword: oldPassword,
    password: password,
  ),
);

void changePasswordSync(
  String source,
  String target, {
  String oldPassword = '',
  String password = '',
}) => withFileBytes(source, (bytes) {
  final document = openChangeable(bytes, oldPassword);
  final file = File(target);
  try {
    _write(document.cos, file, password);
    withFileBytes(target, (written) => _verify(document, written, password));
  } catch (_) {
    if (file.existsSync()) file.deleteSync();
    rethrow;
  }
});

void _write(CosDocument document, File target, String password) {
  final numbers = document.objectNumbers.toList()..sort();
  final random = math.Random.secure();
  Uint8List randomBytes(int length) => Uint8List.fromList([
    for (var i = 0; i < length; i++) random.nextInt(256),
  ]);

  final encrypt = password.isEmpty
      ? null
      : _encryptDictionary(password, randomBytes);
  final handler = encrypt == null
      ? null
      : StandardSecurityHandler.fromEncrypt(
          encrypt,
          null,
          password,
          document.resolve,
        );

  final raf = target.openSync(mode: FileMode.write);
  try {
    var position = 0;
    void write(List<int> bytes) {
      raf.writeFromSync(bytes);
      position += bytes.length;
    }

    final version = double.tryParse(document.version) ?? 1.7;
    write([
      ...'%PDF-${version > 1.7 ? document.version : '1.7'}\n%'.codeUnits,
      0xE2, 0xE3, 0xCF, 0xD3, 0x0A, //
    ]);
    final offsets = <int, int>{};
    final generations = <int, int>{};
    void writeObject(int number, int generation, CosObject object) {
      offsets[number] = position;
      generations[number] = generation;
      final out = BytesBuilder(copy: false);
      CosSerializer(
        out,
        preserveRealPrecision: true,
      ).writeIndirectObject(CosIndirectObject(number, generation, object));
      write(out.takeBytes());
    }

    for (final number in numbers) {
      final generation = _generation(document, number);
      var object = _plain(document, number, generation);
      if (object == null) continue;
      if (handler != null) {
        object = handler.encryptObjectGraph(
          object,
          number,
          generation,
          resolve: document.resolve,
          keepsFileCiphertext: (_) => false,
        );
      }
      writeObject(number, generation, object);
    }
    var size = (numbers.isEmpty ? 0 : numbers.last) + 1;
    final trailer = CosDictionary();
    if (encrypt != null) {
      writeObject(size, 0, encrypt);
      trailer['Encrypt'] = CosReference(size, 0);
      size++;
    }
    trailer['Size'] = CosInteger(size);
    for (final key in const ['Root', 'Info', 'ID']) {
      final value = document.trailer[key];
      if (value != null) trailer[key] = value;
    }
    if (document.resolve(trailer['ID']) is! CosArray) {
      final id = CosString(randomBytes(16), isHex: true);
      trailer['ID'] = CosArray([id, id]);
    }
    final start = position;
    final out = BytesBuilder(copy: false);
    CosXrefTableWriter(out)
      ..writeTable(
        offsets,
        (number) => generations[number]!,
        includeFreeHead: true,
      )
      ..writeTrailer(trailer)
      ..writeEpilogue(start);
    write(out.takeBytes());
    raf.flushSync();
  } finally {
    raf.closeSync();
  }
}

int _generation(CosDocument document, int number) {
  final entry = document.xrefEntry(number);
  return entry != null && entry.type == CosXrefEntryType.inUse
      ? entry.generation
      : 0;
}

/// An object without encryption, or null when it only says how the old file is stored.
CosObject? _plain(CosDocument document, int number, int generation) {
  if (number == 0 || number == document.encryptObjectNumber) return null;
  final object = document.getObject(number, generation);
  if (object is CosNull) return null;
  if (object is CosStream) {
    final type = document.resolve(object.dictionary['Type']);
    if (type is CosName && (type.value == 'XRef' || type.value == 'ObjStm')) {
      return null;
    }
    final payload = _payload(document, object);
    final dictionary = CosDictionary();
    object.dictionary.entries.forEach((key, value) => dictionary[key] = value);
    dictionary['Length'] = CosInteger(payload.length);
    return CosStream(dictionary, payload);
  }
  if (object is CosDictionary && object.entries.containsKey('Linearized')) {
    return null;
  }
  return object;
}

/// The bytes of a stream without encryption, but still compressed.
Uint8List _payload(CosDocument document, CosStream stream) {
  if (!document.isEncrypted) return stream.rawBytes;
  final filter = document.resolve(stream.dictionary['Filter']);
  final first = document.resolve(
    filter is CosArray && filter.items.isNotEmpty ? filter.items.first : filter,
  );
  return document.decodeStreamData(
    stream,
    stopBeforeFilter: first is CosName ? first.value : null,
  );
}

/// The PDF is replaced by what was written, so all of it is compared.
void _verify(PdfDocument source, Uint8List bytes, String password) {
  Never failed() => throw StateError('The new PDF could not be verified.');
  final saved = PdfDocument.open(bytes, password: password);
  if (saved.cos.isEncrypted != password.isNotEmpty ||
      saved.pageCount != source.pageCount ||
      !sameOutlineSnapshot(outlineSnapshot(source), outlineSnapshot(saved))) {
    failed();
  }
  if (password.isNotEmpty) {
    try {
      PdfDocument.open(bytes);
      failed();
    } on CosPasswordException {
      // As it should be.
    }
  }
  for (final number in source.cos.objectNumbers) {
    final generation = _generation(source.cos, number);
    final before = _plain(source.cos, number, generation);
    if (before == null) continue;
    final after = _plain(saved.cos, number, generation);
    if (after == null || !_same(before, after)) failed();
  }
}

bool _same(CosObject a, CosObject b) {
  Uint8List bytesOf(CosObject object) =>
      CosSerializer.serialize(object, preserveRealPrecision: true);
  if (a is CosStream && b is CosStream) {
    return _sameBytes(a.rawBytes, b.rawBytes) &&
        _sameBytes(bytesOf(_dictionary(a)), bytesOf(_dictionary(b)));
  }
  return _sameBytes(bytesOf(a), bytesOf(b));
}

CosDictionary _dictionary(CosStream stream) {
  final result = CosDictionary();
  stream.dictionary.entries.forEach((key, value) => result[key] = value);
  return result;
}

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Algorithms 8 to 10 of ISO 32000-2. The password is that of the user and of the owner, so
/// whoever knows it may do everything.
CosDictionary _encryptDictionary(
  String password,
  Uint8List Function(int length) randomBytes,
) {
  var secret = utf8.encode(password);
  if (secret.length > 127) secret = secret.sublist(0, 127);
  final key = randomBytes(32);
  final noIv = Uint8List(16);

  (Uint8List, Uint8List) lock(List<int> user) {
    final check = randomBytes(8), salt = randomBytes(8);
    return (
      Uint8List.fromList([..._hash(secret, check, user), ...check, ...salt]),
      Aes(_hash(secret, salt, user)).cbcEncrypt(noIv, key),
    );
  }

  final (user, userKey) = lock(const []);
  final (owner, ownerKey) = lock(user);
  // Everything is allowed: -4 as four bytes, then what the standard wants.
  final permissions = Uint8List.fromList([
    0xFC, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, //
    ...'Tadb'.codeUnits,
    ...randomBytes(4),
  ]);
  CosString hex(Uint8List bytes) => CosString(bytes, isHex: true);
  final filter = CosDictionary()
    ..['CFM'] = const CosName('AESV3')
    ..['AuthEvent'] = const CosName('DocOpen')
    ..['Length'] = const CosInteger(32);
  return CosDictionary()
    ..['Filter'] = const CosName('Standard')
    ..['V'] = const CosInteger(5)
    ..['R'] = const CosInteger(6)
    ..['Length'] = const CosInteger(256)
    ..['P'] = const CosInteger(-4)
    ..['U'] = hex(user)
    ..['UE'] = hex(userKey)
    ..['O'] = hex(owner)
    ..['OE'] = hex(ownerKey)
    ..['Perms'] = hex(Aes(key).cbcEncrypt(noIv, permissions))
    ..['CF'] = (CosDictionary()..['StdCF'] = filter)
    ..['StmF'] = const CosName('StdCF')
    ..['StrF'] = const CosName('StdCF');
}

/// Algorithm 2.B of ISO 32000-2.
Uint8List _hash(List<int> password, List<int> salt, List<int> user) {
  var k = sha256.convert([...password, ...salt, ...user]).bytes;
  var e = Uint8List(0);
  for (var round = 0; round < 64 || e.last > round - 32; round++) {
    final part = [...password, ...k, ...user];
    final input = Uint8List(part.length * 64);
    for (var i = 0; i < 64; i++) {
      input.setAll(i * part.length, part);
    }
    e = Aes(k.sublist(0, 16)).cbcEncrypt(k.sublist(16, 32), input);
    final sum = e.take(16).fold(0, (sum, byte) => sum + byte);
    final hash = switch (sum % 3) {
      0 => sha256,
      1 => sha384,
      _ => sha512,
    };
    k = hash.convert(e).bytes;
  }
  return Uint8List.fromList(k.sublist(0, 32));
}
