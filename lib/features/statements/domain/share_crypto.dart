// Locks a file with a password before it leaves the device, and opens it
// again in the browser of whoever has the link and the password. The server
// only ever holds the locked bytes.
//
// Format ("FRS1"): 4-byte magic "FRS1" · 16-byte salt · 12-byte nonce ·
// AES-256-GCM ciphertext with its 16-byte tag. The key is PBKDF2-SHA256 of the
// password, [shareIterations] rounds. The web writes the same format
// (src/lib/statements/shareCrypto.ts); statement_vectors.json pins it.
//
// The web's versions are async (WebCrypto). These are synchronous pure Dart;
// 210,000 PBKDF2 rounds take a noticeable moment, so call them off the UI
// isolate (e.g. `Isolate.run`).

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

const int shareIterations = 210000;
const List<int> _magic = [0x46, 0x52, 0x53, 0x31]; // "FRS1"

Uint8List _keyFor(String password, Uint8List salt, int iterations) {
  final kdf = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
    ..init(Pbkdf2Parameters(salt, iterations, 32));
  return kdf.process(Uint8List.fromList(utf8.encode(password)));
}

GCMBlockCipher _gcm(bool encrypt, Uint8List key, Uint8List nonce) =>
    GCMBlockCipher(AESEngine())..init(
      encrypt,
      AEADParameters(KeyParameter(key), 128, nonce, Uint8List(0)),
    );

Uint8List _randomBytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List<int>.generate(n, (_) => r.nextInt(256)));
}

/// Locks [data]. [salt] and [nonce] are for tests only; normally random.
Uint8List lockFile(
  Uint8List data,
  String password, {
  Uint8List? salt,
  Uint8List? nonce,
  int iterations = shareIterations,
}) {
  final s = salt ?? _randomBytes(16);
  final iv = nonce ?? _randomBytes(12);
  final key = _keyFor(password, s, iterations);
  final sealed = _gcm(true, key, iv).process(data);
  return Uint8List(4 + 16 + 12 + sealed.length)
    ..setRange(0, 4, _magic)
    ..setRange(4, 20, s)
    ..setRange(20, 32, iv)
    ..setRange(32, 32 + sealed.length, sealed);
}

class WrongPasswordError implements Exception {
  const WrongPasswordError();

  String get message => "That password doesn't open this file.";

  @override
  String toString() => 'WrongPasswordError: $message';
}

/// True when [data] is a locked FinRoot file.
bool isLockedFile(Uint8List data) {
  if (data.length <= 48) return false;
  for (var i = 0; i < _magic.length; i++) {
    if (data[i] != _magic[i]) return false;
  }
  return true;
}

/// Opens a locked file. Throws [WrongPasswordError] for a wrong password or damaged file.
Uint8List openFile(
  Uint8List data,
  String password, {
  int iterations = shareIterations,
}) {
  if (!isLockedFile(data)) throw const WrongPasswordError();
  final key = _keyFor(password, Uint8List.sublistView(data, 4, 20), iterations);
  try {
    return _gcm(
      false,
      key,
      Uint8List.sublistView(data, 20, 32),
    ).process(Uint8List.sublistView(data, 32));
  } on InvalidCipherTextException {
    throw const WrongPasswordError();
  } on ArgumentError {
    throw const WrongPasswordError();
  }
}

/// A share password people can read out: 4 groups of 4 letters and digits, no look-alikes.
String makeSharePassword() {
  const alphabet = 'abcdefghjkmnpqrstuvwxyz23456789';
  final bytes = _randomBytes(16);
  final chars = [for (final b in bytes) alphabet[b % alphabet.length]];
  return [
    for (final i in const [0, 4, 8, 12]) chars.sublist(i, i + 4).join(),
  ].join('-');
}

final _padding = RegExp(r'=+$');

/// Base64url without padding, for putting a URL in a link's #fragment.
String toBase64Url(String text) =>
    base64Url.encode(utf8.encode(text)).replaceFirst(_padding, '');

String fromBase64Url(String s) {
  final b64 = s.replaceAll('+', '-').replaceAll('/', '_');
  final padded = b64.padRight(b64.length + (4 - b64.length % 4) % 4, '=');
  return utf8.decode(base64Url.decode(padded), allowMalformed: true);
}
