/// The detached `signature` file of a plugin package (design D9).
///
/// Format: one JSON object in strict UTF-8, read by the same strict reader as
/// the manifest (no duplicate keys, no trailing data, no BOM), at most
/// [maxSignatureBytes] long, with exactly these three string members:
///
/// ```json
/// {"keyId": "ed25519:<43 base64url chars>", "alg": "ed25519", "sig": "<86 base64url chars>"}
/// ```
///
/// * `keyId`: the signing key (see `publisher_keys.dart`; self-certifying);
/// * `alg`: exactly `ed25519` (anything else, including other spellings, is
///   refused);
/// * `sig`: the 64-byte Ed25519 signature in unpadded base64url, canonical
///   spelling only.
///
/// Member order and insignificant whitespace are free; the file is not itself
/// signed. Any deviation is `package.bad-signature`.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import 'ed25519_strict.dart';
import 'publisher_keys.dart';

/// The only accepted `alg` value.
const signatureAlgorithm = 'ed25519';

/// A parsed, well-formed signature file. Being well-formed says nothing about
/// whether the signature verifies.
final class SignatureFile {
  SignatureFile._(this.key, this._signature);

  /// The key named by `keyId`.
  final PublisherKey key;

  final Uint8List _signature;

  /// A copy of the 64 signature bytes.
  Uint8List get signature => Uint8List.fromList(_signature);

  /// Parses [bytes] strictly. Throws [SignatureFormatException] on any
  /// deviation from the format.
  static SignatureFile parse(List<int> bytes) {
    if (bytes.length > maxSignatureBytes) {
      throw const SignatureFormatException('the signature file is too large');
    }
    final Object? json;
    try {
      json = decodeStrictJson(bytes, maxBytes: maxSignatureBytes, maxDepth: 1);
    } on StrictJsonException {
      throw const SignatureFormatException(
        'the signature file is not strict JSON',
      );
    }
    if (json is! Map<String, Object?>) {
      throw const SignatureFormatException(
        'the signature file is not a JSON object',
      );
    }
    if (json.length != 3 ||
        !json.containsKey('keyId') ||
        !json.containsKey('alg') ||
        !json.containsKey('sig')) {
      throw const SignatureFormatException(
        'the signature file must hold exactly keyId, alg and sig',
      );
    }
    final keyId = json['keyId'];
    final alg = json['alg'];
    final sig = json['sig'];
    if (keyId is! String || alg is! String || sig is! String) {
      throw const SignatureFormatException(
        'keyId, alg and sig must be strings',
      );
    }
    if (alg != signatureAlgorithm) {
      throw const SignatureFormatException('unsupported signature algorithm');
    }
    final key = PublisherKey.fromKeyId(keyId);
    if (key == null) {
      throw const SignatureFormatException(
        'keyId is not a well-formed key id of an acceptable Ed25519 key',
      );
    }
    final signature = decodeBase64UrlUnpadded(sig, ed25519SignatureLength);
    if (signature == null) {
      throw const SignatureFormatException(
        'sig is not a canonical unpadded base64url Ed25519 signature',
      );
    }
    return SignatureFile._(key, signature);
  }

  /// Encodes a signature file in the format above (used by the test signing
  /// helper and, later, the SDK pack tool).
  static Uint8List encode({
    required String keyId,
    required List<int> signature,
  }) => utf8.encode(
    jsonEncode({
      'keyId': keyId,
      'alg': signatureAlgorithm,
      'sig': encodeBase64UrlUnpadded(signature),
    }),
  );
}

/// A signature file that does not follow the format. [reason] is fixed text,
/// never content from the file.
final class SignatureFormatException implements Exception {
  const SignatureFormatException(this.reason);

  final String reason;

  @override
  String toString() => 'SignatureFormatException: $reason';
}
