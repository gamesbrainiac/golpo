/// Publisher keys, key ids, trust levels and the injected keyring (design D9).
///
/// Key ids are self-certifying: a key id is `ed25519:` followed by the 32-byte
/// public key in unpadded base64url (RFC 4648 section 5), 51 characters in
/// all. The design fixes the signature file as `{ keyId, alg, sig }` with no
/// room for a public key, and also requires that a package signed by a key
/// the host does not know is still verified and its key pinned (D9: "Signed
/// unverified plugins still have their key pinned"). Carrying the key in the
/// id makes both possible without an extra field: any signature can be
/// checked, and pinning a key id pins the key itself, so a different key can
/// never claim a pinned id.
///
/// The keyring says which keys the host trusts and how much. No key is
/// hard-coded here; the app injects the first-party key (design D9:
/// `packages/golpo_plugin_host/assets/trust/`) and, later, the keys pinned by
/// installed plugins.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';

import 'ed25519_strict.dart';

/// The trust a package is installed with. v1 has exactly two levels
/// (`openspec/config.yaml`; `verified` is deferred to the registry, D18).
enum TrustLevel {
  /// Signed by the owner's first-party plugin key.
  firstParty,

  /// Signed by any other key, or not signed at all.
  unverified,
}

/// Prefix of every key id; names the algorithm.
const keyIdPrefix = 'ed25519:';

/// Length of a key id: the prefix plus 43 base64url characters.
const keyIdLength = 51;

/// An Ed25519 public key that passed the strict checks (canonical encoding,
/// not of small order), with its key id and fingerprint.
final class PublisherKey {
  PublisherKey._(this._bytes)
    : keyId = '$keyIdPrefix${encodeBase64UrlUnpadded(_bytes)}',
      fingerprint = _hex(const DartSha256().hashSync(_bytes).bytes);

  /// The key for [publicKey] (32 bytes), or null when the bytes are not an
  /// acceptable Ed25519 public key.
  static PublisherKey? fromBytes(List<int> publicKey) {
    if (publicKey.length != ed25519PublicKeyLength) return null;
    final bytes = Uint8List.fromList(publicKey);
    if (!isAcceptableEd25519PublicKey(bytes)) return null;
    return PublisherKey._(bytes);
  }

  /// The key named by [keyId], or null when [keyId] is not exactly a
  /// well-formed key id of an acceptable public key.
  static PublisherKey? fromKeyId(String keyId) {
    if (keyId.length != keyIdLength || !keyId.startsWith(keyIdPrefix)) {
      return null;
    }
    final bytes = decodeBase64UrlUnpadded(
      keyId.substring(keyIdPrefix.length),
      ed25519PublicKeyLength,
    );
    return bytes == null ? null : fromBytes(bytes);
  }

  final Uint8List _bytes;

  /// `ed25519:<base64url public key>`: what manifests and signature files
  /// name, and what an install pins.
  final String keyId;

  /// Lowercase hex SHA-256 of the raw public key, for display and audit.
  final String fingerprint;

  /// A copy of the 32 raw public key bytes.
  Uint8List get publicKey => Uint8List.fromList(_bytes);

  @override
  bool operator ==(Object other) =>
      other is PublisherKey && other.keyId == keyId;

  @override
  int get hashCode => keyId.hashCode;

  @override
  String toString() => 'PublisherKey($keyId)';
}

/// A key the host knows and the trust it grants.
final class KeyringEntry {
  const KeyringEntry(this.key, this.trust);

  final PublisherKey key;
  final TrustLevel trust;
}

/// Source of the keys the host knows (injected; design D9).
abstract interface class PublisherKeyring {
  /// The entry for [keyId], or null when the key is unknown.
  KeyringEntry? lookup(String keyId);
}

/// A fixed, in-memory [PublisherKeyring].
final class InMemoryKeyring implements PublisherKeyring {
  /// Throws [ArgumentError] when a key id appears twice.
  InMemoryKeyring(Iterable<KeyringEntry> entries) {
    for (final e in entries) {
      if (_entries.containsKey(e.key.keyId)) {
        throw ArgumentError.value(
          e.key.keyId,
          'entries',
          'key listed more than once',
        );
      }
      _entries[e.key.keyId] = e;
    }
  }

  /// A keyring that knows no key: every signed package is unverified.
  InMemoryKeyring.empty();

  final _entries = <String, KeyringEntry>{};

  @override
  KeyringEntry? lookup(String keyId) => _entries[keyId];
}

/// [bytes] in base64url (RFC 4648 section 5) without padding.
String encodeBase64UrlUnpadded(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');

final _base64UrlChars = RegExp(r'^[A-Za-z0-9_-]*$');

/// Decodes unpadded base64url [text] that must encode exactly [length] bytes
/// in its one canonical spelling (no padding, no other alphabet, no
/// whitespace, unused trailing bits zero). Returns null otherwise.
Uint8List? decodeBase64UrlUnpadded(String text, int length) {
  final expectedChars = (length * 4 + 2) ~/ 3;
  if (text.length != expectedChars || !_base64UrlChars.hasMatch(text)) {
    return null;
  }
  final Uint8List bytes;
  try {
    bytes = base64Url.decode(base64Url.normalize(text));
  } on FormatException {
    return null;
  }
  if (bytes.length != length) return null;
  // Re-encoding catches non-zero unused bits, the one remaining way to spell
  // the same bytes differently.
  if (encodeBase64UrlUnpadded(bytes) != text) return null;
  return bytes;
}

String _hex(List<int> bytes) {
  final b = StringBuffer();
  for (final byte in bytes) {
    b.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return b.toString();
}
