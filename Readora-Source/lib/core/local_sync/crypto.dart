import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

final _random = Random.secure();

Uint8List randomBytes(int n) =>
    Uint8List.fromList(List.generate(n, (_) => _random.nextInt(256)));

/// 32 hex characters, unique across devices.
String newId() =>
    randomBytes(16).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final _aead = Xchacha20.poly1305Aead();
const _nonceLength = 24;
const _macLength = 16;

/// Above this size the work moves off the UI thread.
const _isolateThreshold = 64 * 1024;

/// Encrypts [data]. [context] ties it to its place, so stored items can't be swapped.
/// Layout: nonce, ciphertext, tag.
Future<Uint8List> seal(Uint8List key, String context, List<int> data) {
  Future<Uint8List> work() async {
    final box = await _aead.encrypt(data,
        secretKey: SecretKey(key), nonce: randomBytes(_nonceLength), aad: utf8.encode(context));
    return box.concatenation();
  }

  return data.length > _isolateThreshold ? Isolate.run(work) : work();
}

class WrongKey implements Exception {
  @override
  String toString() => "The data can't be decrypted with this key.";
}

Future<Uint8List> unseal(Uint8List key, String context, Uint8List data) {
  Future<Uint8List> work() async {
    if (data.length < _nonceLength + _macLength) throw WrongKey();
    try {
      final box = SecretBox.fromConcatenation(data,
          nonceLength: _nonceLength, macLength: _macLength);
      return Uint8List.fromList(
          await _aead.decrypt(box, secretKey: SecretKey(key), aad: utf8.encode(context)));
    } on SecretBoxAuthenticationError {
      throw WrongKey();
    }
  }

  return data.length > _isolateThreshold ? Isolate.run(work) : work();
}
