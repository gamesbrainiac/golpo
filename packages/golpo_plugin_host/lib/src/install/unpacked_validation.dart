/// Validation of a staged unpacked package (task 1.15 of add-plugin-runtime;
/// design D9, D10, D15; plugin-package spec, "Unpacked form is verified like
/// an archive", "Bundle integrity hash", "Publisher signature", "Canonical
/// manifest form", "API version negotiation"; threats T10, T11).
///
/// The files of an unpacked package arrive one by one from a host nobody
/// vouches for, so the manifest's `bundle.sha256` is what binds the bundle
/// to the (possibly signed) manifest. [UnpackedPackageValidator.validate]
/// takes the [StagedPackage] that `UnpackedSource.stage` produced and either
/// returns a [ValidatedUnpackedPackage] or throws a [PackageException] with
/// the staging directory removed.
///
/// Design D15 requires one code path after staging, so the checks are
/// [PackageVerifier.verify], unchanged, followed by the installer's API
/// check. In order, the first failing step stopping validation:
///
/// 1. App Store-safe mode: `package.unpacked-disabled` (design D10; the
///    adapter refuses first, this repeats it so a staging made by other
///    means cannot get through).
/// 2. The staged `manifest.json` on disk equals the bytes that were read
///    (`package.unreadable`).
/// 3. Strict JSON read: `manifest.malformed`, `manifest.duplicate-key`,
///    `manifest.invalid-utf8` (every error of the strict reader).
/// 4. Canonical form (RFC 8785) of the manifest exactly as decoded:
///    `manifest.malformed` when it has none. The fetched file itself need
///    not be canonical: the spec ("Reordered keys still verify") has the
///    signature cover the canonical bytes, not the bytes as served.
/// 5. Hash declarations: a `bundle` (or `icon`) section without `sha256` is
///    `package.hash-missing`; a `sha256` that is not 64 lowercase hex
///    digits is `manifest.invalid-field`. The bundle hash is mandatory, the
///    icon hash is mandatory whenever an icon is declared (as for archives).
/// 6. Manifest validation, all field errors in one pass (`manifest.*`).
/// 7. Signature, when present or when the manifest names a `keyId`: key id
///    form (`manifest.invalid-field`), signature file, algorithm, key ids
///    equal, Ed25519 over the canonical bytes (`package.bad-signature`),
///    then the injected keyring decides the trust. A stripped signature
///    (manifest names a key, no `signature` beside it) is
///    `package.bad-signature`, never unsigned.
/// 8. File hashes: the staged bundle and icon are re-read from disk, hashed
///    with SHA-256 and compared in constant time with the declared values
///    (`package.hash-mismatch`, field `bundle.sha256` or `icon.sha256`).
/// 9. API version against [hostApi]: `package.api-too-new` or
///    `package.api-unsupported`. Both refuse the install (plugin-management
///    spec, "Unsupported API version handling"); "Needs update" applies only
///    to a plugin that is already installed.
///
/// Revocation, key pinning, downgrades and the store-flavour trust policy
/// are not checked here: the installer applies them to the
/// [ValidatedUnpackedPackage.package] exactly as to an archive.
///
/// No step parses, compiles or evaluates the bundle: it is only hashed. This
/// library imports nothing that can reach the plugin runtime (a test walks
/// its imports), and the bundle's only reader is the chunked SHA-256 of
/// `package_integrity.dart`.
///
/// A [ValidatedUnpackedPackage] can only be made here, so code that takes
/// one (the installer's unpacked entry, task 5.23) cannot be handed an
/// unvalidated staging.
library;

import 'dart:io';

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import 'archive_reader.dart';
import 'package_verifier.dart';
import 'publisher_keys.dart';
import 'unpacked_source.dart' show unpackedDisabledException;

/// An unpacked package that passed every check of
/// [UnpackedPackageValidator.validate]. Still staged: whoever takes it
/// commits or discards [package]'s staging.
final class ValidatedUnpackedPackage {
  const ValidatedUnpackedPackage._(this.package, this.apiVersion);

  /// The verified package: manifest, trust, hashes and staged files.
  final VerifiedPackage package;

  /// The API version whose behaviour the plugin receives.
  final ApiVersion apiVersion;
}

/// Validates staged unpacked packages.
final class UnpackedPackageValidator {
  /// [keyring] is the one the installer verifies archives with.
  /// [storeSafe] null means the build's own setting; it can only tighten
  /// ([resolveStoreSafe]).
  UnpackedPackageValidator({
    required this.keyring,
    this.hostApi = hostSupportedApi,
    bool? storeSafe,
    List<ManifestValidator>? validators,
  }) : storeSafe = resolveStoreSafe(storeSafe),
       _verifier = PackageVerifier(keyring: keyring, validators: validators);

  /// The keys the host knows.
  final PublisherKeyring keyring;

  /// The plugin API the host supports.
  final HostApiSupport hostApi;

  /// App Store-safe mode: unpacked packages are refused.
  final bool storeSafe;

  final PackageVerifier _verifier;

  /// Validates [staged]. On failure its staging directory is removed and a
  /// [PackageException] is thrown; no partial result is ever returned.
  Future<ValidatedUnpackedPackage> validate(StagedPackage staged) async {
    // Task 5.27: a store build compiles the rest out.
    if (golpoStoreSafe) {
      await _discardQuietly(staged);
      throw unpackedDisabledException();
    }
    if (storeSafe) {
      await _discardQuietly(staged);
      throw PackageException.single(
        const PackageError(
          PackageErrorCode.packageUnpackedDisabled,
          detail: 'unpacked installs are not available in App Store-safe mode',
        ),
      );
    }
    // Steps 2 to 8; the verifier removes the staging on failure.
    final verified = await _verifier.verify(staged);
    switch (checkApiCompatibility(
      verified.manifest.apiVersion,
      host: hostApi,
    )) {
      case ApiIncompatible(:final error):
        await _discardQuietly(staged);
        throw PackageException.single(error);
      case ApiCompatible(:final version):
        return ValidatedUnpackedPackage._(verified, version);
    }
  }
}

Future<void> _discardQuietly(StagedPackage staged) async {
  try {
    await staged.discard();
  } on FileSystemException {
    // The caller still gets the validation error.
  }
}
