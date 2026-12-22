/// Encrypted-file fixtures for the decryption tests and steps (task 3.9).
/// The fixtures are made with `package:cryptography` (`DartAesCtr`,
/// `DartAesGcm`), a different implementation from the GCM decryptor's
/// `package:pointycastle`, so a fixture that decrypts checks one against the
/// other on top of the known-answer vectors.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';

/// Bytes from hex.
Uint8List hexBytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);

/// Lower-case hex of [bytes].
String hexText(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// A key no test data contains by chance: 32 distinct high bytes.
final recognisableKey = Uint8List.fromList(List.generate(32, (i) => 0xc0 + i));

/// A CTR initial counter block that is easy to spot too.
final recognisableCtrIv = Uint8List.fromList(
  List.generate(16, (i) => 0x90 + i),
);

/// A GCM nonce that is easy to spot.
final recognisableGcmIv = Uint8List.fromList(
  List.generate(12, (i) => 0xa0 + i),
);

/// "Plain audio": bytes that are not all alike, over several chunks.
final fixturePlaintext = Uint8List.fromList(
  List.generate(5000, (i) => (i * 31 + 7) & 0xff),
);

/// [plain] under AES-CTR with the full 16-byte [iv] as initial counter
/// block (128-bit big-endian increment, NIST SP 800-38A).
Future<Uint8List> encryptCtr(
  List<int> plain,
  List<int> key,
  List<int> iv,
) async {
  final box = await DartAesCtr(
    macAlgorithm: MacAlgorithm.empty,
    secretKeyLength: key.length,
  ).encrypt(plain, secretKey: SecretKeyData(key), nonce: iv);
  return Uint8List.fromList(box.cipherText);
}

/// [plain] under AES-256-GCM with the 12-byte [iv], no associated data, as
/// the file a store serves: ciphertext then the 16-byte tag.
Uint8List encryptGcm(List<int> plain, List<int> key, List<int> iv) {
  final box = DartAesGcm.with256bits().encryptSync(
    plain,
    secretKeyData: SecretKeyData(key),
    nonce: iv,
  );
  return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
}

/// [bytes] with bit 0 of byte [index] flipped.
Uint8List flipBit(List<int> bytes, int index) =>
    Uint8List.fromList(bytes)..[index] ^= 0x01;

/// Every form [bytes] could take in a text: raw (as Latin-1 characters),
/// hex in both cases, base64 standard and URL-safe, padded or not.
List<String> secretForms(List<int> bytes) {
  final b64 = base64.encode(bytes);
  final url = base64Url.encode(bytes);
  return {
    String.fromCharCodes(bytes),
    hexText(bytes),
    hexText(bytes).toUpperCase(),
    b64,
    b64.replaceAll('=', ''),
    url,
    url.replaceAll('=', ''),
  }.toList();
}

/// The CTR material of the fixtures.
FileKeyMaterial ctrMaterial({List<int>? key}) => FileKeyMaterial(
  scheme: ContentKeyScheme.aes256Ctr,
  key: key ?? recognisableKey,
  iv: recognisableCtrIv,
);

/// The GCM material of the fixtures.
FileKeyMaterial gcmMaterial({List<int>? key}) => FileKeyMaterial(
  scheme: ContentKeyScheme.aes256Gcm,
  key: key ?? recognisableKey,
  iv: recognisableGcmIv,
);
