/// TEST ONLY: Ed25519 signing for plugin package tests and fixtures.
///
/// Never import this from `lib/` and never use its keys outside tests. The
/// real first-party key is held offline by the owner and is used only in the
/// manual signing workflow (design D9, add-reference-plugins D5). This helper
/// exists so the unit tests, the BDD steps and the `tools/plugin-fixtures/`
/// generator (task 1.9) sign packages with one implementation of the format:
/// the key id and signature file encodings come from the host library itself
/// (`PublisherKey`, `SignatureFile.encode`), and the signed bytes are
/// `canonicalJson` of the manifest object, exactly what the verifier checks.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'package_archive.dart';
import 'zip_builder.dart';

/// A TEST-ONLY Ed25519 key pair.
final class TestSigningKey {
  TestSigningKey._(this._keyPair, this.key);

  /// The key pair derived from a 32-byte [seed] (RFC 8032 private key).
  static Future<TestSigningKey> fromSeed(List<int> seed) async {
    final pair = await DartEd25519().newKeyPairFromSeed(seed);
    final publicKey = await pair.extractPublicKey();
    final key = PublisherKey.fromBytes(publicKey.bytes);
    if (key == null) throw StateError('seed gives an unusable public key');
    return TestSigningKey._(pair, key);
  }

  /// A deterministic key for [label] (seed = SHA-256 of the label), so
  /// fixtures are reproducible.
  static Future<TestSigningKey> fromLabel(String label) =>
      fromSeed(const DartSha256().hashSync(utf8.encode(label)).bytes);

  /// A fresh random key.
  static Future<TestSigningKey> generate() async {
    final pair = await DartEd25519().newKeyPair();
    return fromSeed(await pair.extractPrivateKeyBytes());
  }

  final SimpleKeyPair _keyPair;

  /// The public key, key id and fingerprint.
  final PublisherKey key;

  String get keyId => key.keyId;

  /// Signs raw [message] bytes.
  Future<Uint8List> signBytes(List<int> message) async {
    final signature = await DartEd25519().sign(message, keyPair: _keyPair);
    return Uint8List.fromList(signature.bytes);
  }

  /// Signs the canonical form of [manifest] and returns the `signature` file
  /// bytes. [keyId] overrides the key id written into the file.
  Future<Uint8List> signatureFileFor(
    Map<String, Object?> manifest, {
    String? keyId,
  }) async => SignatureFile.encode(
    keyId: keyId ?? this.keyId,
    signature: await signBytes(canonicalJson(manifest)),
  );
}

/// The manifest object of a package with [bundle] and optional icon, naming
/// [keyId] when given, with [overrides] applied last.
Map<String, Object?> packageManifest({
  List<int>? bundle,
  bool withIcon = true,
  String? keyId,
  Map<String, Object?> overrides = const {},
}) => jsonDecode(
  utf8.decode(
    manifestBytes(
      bundle: bundle,
      iconName: withIcon ? 'icon.png' : null,
      overrides: {'keyId': ?keyId, ...overrides},
    ),
  ),
) as Map<String, Object?>;

/// The zip entries of a package signed by [signer] (or unsigned when null).
///
/// [manifestText] turns the signed manifest object into the stored
/// `manifest.json` text (default `jsonEncode`), so a test can re-serialise
/// it. [bundle] and [icon] are the bytes the manifest hashes;
/// [storedBundle] and [storedIcon] replace what is stored in the archive.
Future<List<ZipEntry>> signedPackageEntries(
  TestSigningKey? signer, {
  List<int>? bundle,
  bool withIcon = true,
  Map<String, Object?> overrides = const {},
  String Function(Map<String, Object?> manifest)? manifestText,
  List<int>? storedBundle,
  List<int>? storedIcon,
  List<int>? signature,
}) async {
  final bundleBytes = bundle ?? utf8.encode(bundleSource);
  final manifest = packageManifest(
    bundle: bundleBytes,
    withIcon: withIcon,
    keyId: signer?.keyId,
    overrides: overrides,
  );
  final signatureBytes = signature ?? await signer?.signatureFileFor(manifest);
  return [
    ZipEntry(
      'manifest.json',
      utf8.encode((manifestText ?? jsonEncode)(manifest)),
    ),
    ZipEntry('plugin.js', storedBundle ?? bundleBytes),
    if (withIcon) ZipEntry('icon.png', storedIcon ?? pngIcon),
    if (signatureBytes != null) ZipEntry('signature', signatureBytes),
  ];
}

/// The package [archive] signed again by [signer]: the same manifest (but for
/// the key id, and [version] when given), bundle and icon, whoever signed it
/// before.
Future<Uint8List> signPackageAgain(
  Stream<List<int>> archive,
  TestSigningKey signer, {
  String? version,
}) async {
  final base = Directory.systemTemp.createTempSync('golpo-sign-again-');
  try {
    final staged = await ArchiveReader(stagingBase: base).readStream(archive);
    final manifest =
        jsonDecode(utf8.decode(staged.manifestBytes)) as Map<String, Object?>
          ..['keyId'] = signer.keyId;
    if (version != null) manifest['version'] = version;
    return buildZip([
      ZipEntry(manifestEntryName, utf8.encode(jsonEncode(manifest))),
      for (final f in [staged.bundle, ?staged.icon])
        ZipEntry(f.name, File(f.path).readAsBytesSync()),
      ZipEntry(signatureEntryName, await signer.signatureFileFor(manifest)),
    ]);
  } finally {
    base.deleteSync(recursive: true);
  }
}

/// A revocation list file for the `list` object [body] signed by [signer]
/// (`RevocationList.messageToSign`), as the shipped asset is written.
/// [keyId] overrides the key id written into the file.
Future<Uint8List> signRevocationList(
  Map<String, Object?> body,
  TestSigningKey signer, {
  String? keyId,
}) async => RevocationList.encode(
  body,
  keyId: keyId ?? signer.keyId,
  signature: await signer.signBytes(RevocationList.messageToSign(body)),
);
