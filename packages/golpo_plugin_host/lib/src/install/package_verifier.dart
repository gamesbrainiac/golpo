/// Integrity and signature verification of a staged package (task 1.8 of
/// add-plugin-runtime; design D9; threats T10, T11).
///
/// [PackageVerifier.verify] is the one step the install pipeline runs after
/// the archive reader (and, later, the unpacked-source adapter): staged
/// package in, [VerifiedPackage] out, or a [PackageException] with the
/// staging directory removed. Nothing from a rejected package reaches the
/// caller, and no plugin code is parsed here: the bundle is only hashed.
///
/// What is signed: the RFC 8785 (JCS) canonical form of the manifest exactly
/// as the strict reader decoded it from `manifest.json` (every member,
/// including unknown ones and `keyId`), as UTF-8 bytes. Nothing else: the
/// bundle and icon are bound through `bundle.sha256` and `icon.sha256`
/// inside those bytes, and the signature file is not covered. Because the
/// canonical form is signed, re-serialising the manifest with other
/// whitespace or key order does not affect verification, while any change of
/// a value does.
///
/// Classification:
///
/// * signature by a keyring key of trust `firstParty` -> [FirstPartySigned];
/// * signature by any other key (in the keyring as unverified, or unknown)
///   -> [PublisherSigned], trust `unverified`, key recorded for pinning
///   (design D9: "Signed unverified plugins still have their key pinned");
/// * no signature file and no `keyId` in the manifest -> [Unsigned], trust
///   `unverified`. Whether an unverified package may be installed at all
///   (App Store-safe mode, update rules) is decided by the installer;
/// * anything else is `package.bad-signature` and never downgrades to
///   unsigned: a malformed signature file, an unsupported algorithm, a
///   signature that does not verify, a signature file without a manifest
///   `keyId`, a `keyId` in the manifest and signature file that differ, and
///   a manifest naming a `keyId` whose signature file is missing (a stripped
///   signature).
///
/// Check order: strict manifest read, hash declarations, manifest
/// validation, signature, then bundle and icon hashes; the first failing
/// stage stops verification.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import 'archive_reader.dart';
import 'ed25519_strict.dart';
import 'package_integrity.dart';
import 'publisher_keys.dart';
import 'signature_file.dart';

/// How a verified package is signed and the trust that follows.
sealed class PackageTrust {
  const PackageTrust();

  /// The trust level to install with.
  TrustLevel get level;

  /// The key that signed the package, null when unsigned. Its `keyId` is
  /// what an install pins for the update rules.
  PublisherKey? get publisherKey;
}

/// Signed by a first-party key of the keyring.
final class FirstPartySigned extends PackageTrust {
  const FirstPartySigned(this.publisherKey);

  @override
  final PublisherKey publisherKey;

  @override
  TrustLevel get level => TrustLevel.firstParty;

  @override
  String toString() => 'FirstPartySigned(${publisherKey.keyId})';
}

/// Signed, and the signature verifies, but not by a first-party key.
final class PublisherSigned extends PackageTrust {
  const PublisherSigned(this.publisherKey, {required this.knownKey});

  @override
  final PublisherKey publisherKey;

  /// Whether the keyring lists the key (as unverified), for example because
  /// an installed plugin pinned it.
  final bool knownKey;

  @override
  TrustLevel get level => TrustLevel.unverified;

  @override
  String toString() => 'PublisherSigned(${publisherKey.keyId})';
}

/// No signature file and no key named by the manifest.
final class Unsigned extends PackageTrust {
  const Unsigned();

  @override
  TrustLevel get level => TrustLevel.unverified;

  @override
  PublisherKey? get publisherKey => null;

  @override
  String toString() => 'Unsigned()';
}

/// A staged package whose manifest, hashes and signature all checked out.
final class VerifiedPackage {
  VerifiedPackage._({
    required this.staged,
    required this.manifest,
    required Uint8List manifestBytes,
    required Uint8List canonicalManifest,
    required this.trust,
    required this.hashes,
  }) : _manifestBytes = Uint8List.fromList(manifestBytes),
       _canonicalManifest = Uint8List.fromList(canonicalManifest);

  /// The staged files (committed by the installer).
  final StagedPackage staged;

  /// The validated manifest.
  final PluginManifest manifest;

  final Uint8List _manifestBytes;
  final Uint8List _canonicalManifest;

  /// How the package is signed and the resulting trust.
  final PackageTrust trust;

  /// The verified SHA-256 of the bundle and icon.
  final PackageHashes hashes;

  /// A copy of the `manifest.json` bytes that were verified.
  Uint8List get manifestBytes => Uint8List.fromList(_manifestBytes);

  /// A copy of the canonical manifest bytes (what a signature covers).
  Uint8List get canonicalManifest => Uint8List.fromList(_canonicalManifest);

  /// Fingerprint of the signing key, null when unsigned.
  String? get publisherKeyFingerprint => trust.publisherKey?.fingerprint;
}

/// Verifies staged packages against an injected [PublisherKeyring].
final class PackageVerifier {
  PackageVerifier({required this.keyring, List<ManifestValidator>? validators})
    : _validators = validators == null ? null : List.unmodifiable(validators);

  /// The keys the host knows.
  final PublisherKeyring keyring;

  /// Semantic manifest validators; null means `defaultManifestValidators`.
  final List<ManifestValidator>? _validators;

  /// Verifies [staged]. On failure the staging directory is removed and a
  /// [PackageException] is thrown; no partial result is ever returned.
  Future<VerifiedPackage> verify(StagedPackage staged) async {
    try {
      return await _verify(staged);
    } on PackageException {
      await _discardQuietly(staged);
      rethrow;
    } on FileSystemException {
      await _discardQuietly(staged);
      throw PackageException.single(
        const PackageError(
          PackageErrorCode.packageUnreadable,
          detail: 'a staged file could not be read',
        ),
      );
    } catch (_) {
      await _discardQuietly(staged);
      rethrow;
    }
  }

  Future<VerifiedPackage> _verify(StagedPackage staged) async {
    final manifestBytes = Uint8List.fromList(staged.manifestBytes);
    await _checkStagedManifest(staged, manifestBytes);

    final Object? json;
    try {
      json = decodeStrictJson(manifestBytes);
    } on StrictJsonException catch (e) {
      throw PackageException.single(e.error);
    }
    if (json is! Map<String, Object?>) {
      throw PackageException.single(
        const PackageError(
          PackageErrorCode.manifestMalformed,
          detail: 'top level is not an object',
        ),
      );
    }
    final Uint8List canonical;
    try {
      canonical = canonicalJson(json);
    } on CanonicalJsonException {
      throw PackageException.single(
        const PackageError(
          PackageErrorCode.manifestMalformed,
          detail: 'the manifest has no canonical form',
        ),
      );
    }

    final hashErrors = checkHashDeclarations(json);
    if (hashErrors.isNotEmpty) throw PackageException(hashErrors);

    final parsed = validateManifest(json, validators: _validators);
    final manifest = parsed.manifest;
    if (manifest == null) throw PackageException(parsed.errors);

    final trust = await _checkSignature(staged, manifest, canonical);
    final hashes = await checkIntegrity(staged, manifest);

    return VerifiedPackage._(
      staged: staged,
      manifest: manifest,
      manifestBytes: manifestBytes,
      canonicalManifest: canonical,
      trust: trust,
      hashes: hashes,
    );
  }

  /// The staged `manifest.json` on disk must still be the bytes the reader
  /// checked, so the installer commits what was verified.
  Future<void> _checkStagedManifest(
    StagedPackage staged,
    Uint8List manifestBytes,
  ) async {
    final onDisk = await sha256OfFile(
      staged.manifest.path,
      maxBytes: maxManifestBytes,
    );
    final inMemory = hexOf(const DartSha256().hashSync(manifestBytes).bytes);
    if (!constantTimeEquals(onDisk, inMemory)) {
      throw PackageException.single(
        const PackageError(
          PackageErrorCode.packageUnreadable,
          field: manifestEntryName,
          detail: 'the staged manifest changed after it was read',
        ),
      );
    }
  }

  Future<PackageTrust> _checkSignature(
    StagedPackage staged,
    PluginManifest manifest,
    Uint8List canonical,
  ) async {
    final manifestKeyId = manifest.keyId;
    if (manifestKeyId != null &&
        PublisherKey.fromKeyId(manifestKeyId) == null) {
      throw PackageException.single(
        const PackageError(
          PackageErrorCode.manifestInvalidField,
          field: 'keyId',
          detail: 'not a well-formed key id of an acceptable Ed25519 key',
        ),
      );
    }

    final signatureFile = staged.signature;
    if (signatureFile == null) {
      if (manifestKeyId != null) {
        throw _badSignature(
          'the manifest names a signing key but the package has no signature',
        );
      }
      return const Unsigned();
    }

    final SignatureFile signature;
    try {
      signature = SignatureFile.parse(
        await _readBounded(signatureFile.path, maxSignatureBytes),
      );
    } on SignatureFormatException catch (e) {
      throw _badSignature(e.reason);
    }
    if (manifestKeyId == null) {
      throw _badSignature(
        'the package is signed but its manifest names no key',
      );
    }
    if (!constantTimeEquals(manifestKeyId, signature.key.keyId)) {
      throw _badSignature(
        'the signature file and the manifest name different keys',
      );
    }
    final key = signature.key;
    final ok = await verifyEd25519Strict(
      message: canonical,
      signature: signature.signature,
      publicKey: key.publicKey,
    );
    if (!ok) {
      throw _badSignature('the signature does not verify for this manifest');
    }

    final entry = keyring.lookup(key.keyId);
    if (entry == null) return PublisherSigned(key, knownKey: false);
    if (entry.key.keyId != key.keyId) {
      // A keyring answering for a different key is a host bug; fail closed.
      throw _badSignature('the keyring returned a different key');
    }
    return switch (entry.trust) {
      TrustLevel.firstParty => FirstPartySigned(key),
      TrustLevel.unverified => PublisherSigned(key, knownKey: true),
    };
  }
}

PackageException _badSignature(String detail) => PackageException.single(
  PackageError(
    PackageErrorCode.packageBadSignature,
    field: signatureEntryName,
    detail: detail,
  ),
);

/// Reads at most [maxBytes] from [path]; a longer file is a bad signature.
Future<Uint8List> _readBounded(String path, int maxBytes) async {
  final handle = await File(path).open();
  try {
    final length = await handle.length();
    if (length > maxBytes) {
      throw _badSignature('the signature file is too large');
    }
    final bytes = await handle.read(length);
    if (bytes.length != length) {
      throw _badSignature('the signature file changed while it was read');
    }
    return bytes;
  } finally {
    await handle.close();
  }
}

Future<void> _discardQuietly(StagedPackage staged) async {
  try {
    await staged.discard();
  } on FileSystemException {
    // The caller still gets the original error.
  }
}
