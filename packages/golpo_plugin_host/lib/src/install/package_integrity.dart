/// Bundle and icon integrity (plugin-package spec, "Bundle integrity hash";
/// design D9: the canonical manifest, which the signature covers, embeds
/// `bundle.sha256` and `icon.sha256`, so these hashes bind the files to the
/// signature).
///
/// Declared hashes must be exactly 64 lowercase hex characters. The staged
/// files are hashed again from disk (the copy that will be committed), not
/// taken from the archive reader's record, and compared in constant time.
/// Errors name the manifest field only; no declared or computed value and no
/// file content is copied into an error.
library;

import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import 'archive_reader.dart';

final _sha256Hex = RegExp(r'^[0-9a-f]{64}$');

/// Whether [value] is a well-formed declared hash: 64 lowercase hex digits.
bool isSha256Hex(String value) => _sha256Hex.hasMatch(value);

/// Checks the hash declarations in the raw, strictly decoded manifest before
/// structural parsing (which would report a missing `bundle.sha256` as
/// `manifest.missing-field`): a `bundle` or `icon` section without `sha256`
/// is `package.hash-missing`; a `sha256` string that is not 64 lowercase hex
/// digits is `manifest.invalid-field`. Other shapes are left to the parser.
List<PackageError> checkHashDeclarations(Map<String, Object?> manifest) => [
  for (final section in const ['bundle', 'icon'])
    if (manifest[section] case final Map<String, Object?> map)
      if (map['sha256'] == null)
        PackageError(
          PackageErrorCode.packageHashMissing,
          field: '$section.sha256',
          detail: 'the $section declares no SHA-256',
        )
      else if (map['sha256'] case final String sha when !isSha256Hex(sha))
        PackageError(
          PackageErrorCode.manifestInvalidField,
          field: '$section.sha256',
          detail: 'expected 64 lowercase hexadecimal digits',
        ),
];

/// Compares two strings in time that depends only on their lengths (public:
/// both are 64-character hashes here).
bool constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

/// Lowercase hex SHA-256 of the file at [path], read in chunks. Throws
/// [PackageException] (`package.too-large`) past [maxBytes].
Future<String> sha256OfFile(
  String path, {
  int maxBytes = maxPackageBytes,
}) async {
  final sink = const DartSha256().newHashSink();
  var total = 0;
  await for (final chunk in File(path).openRead()) {
    total += chunk.length;
    if (total > maxBytes) {
      throw PackageException.single(
        const PackageError(
          PackageErrorCode.packageTooLarge,
          detail: 'a staged file grew past the package limit',
        ),
      );
    }
    sink.add(chunk);
  }
  sink.close();
  return hexOf(sink.hashSync().bytes);
}

/// Lowercase hex of [bytes].
String hexOf(List<int> bytes) {
  final b = StringBuffer();
  for (final byte in bytes) {
    b.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return b.toString();
}

/// The verified hashes of a package's files.
final class PackageHashes {
  const PackageHashes({required this.bundle, this.icon});

  /// Lowercase hex SHA-256 of the bundle.
  final String bundle;

  /// Lowercase hex SHA-256 of the icon, when there is one.
  final String? icon;
}

/// Checks that the staged bundle and icon are the files [manifest] declares
/// and that their bytes on disk hash to the declared values. Throws
/// [PackageException] on the first problem.
Future<PackageHashes> checkIntegrity(
  StagedPackage staged,
  PluginManifest manifest,
) async {
  final bundle = staged.bundle;
  if (bundle.name != manifest.bundle.file) {
    throw PackageException.single(
      const PackageError(
        PackageErrorCode.packageBundleMissing,
        field: 'bundle.file',
        detail: 'the staged bundle is not the file the manifest names',
      ),
    );
  }
  final declaredIcon = manifest.icon;
  final stagedIcon = staged.icon;
  if (declaredIcon == null && stagedIcon != null) {
    throw PackageException.single(
      const PackageError(
        PackageErrorCode.packageUnexpectedEntry,
        field: 'icon',
        detail: 'an icon is staged but the manifest declares none',
      ),
    );
  }
  if (declaredIcon != null &&
      (stagedIcon == null || stagedIcon.name != declaredIcon.file)) {
    throw PackageException.single(
      const PackageError(
        PackageErrorCode.manifestInvalidField,
        field: 'icon.file',
        detail: 'the staged icon is not the file the manifest names',
      ),
    );
  }

  final bundleHash = await _checkFile(
    bundle.path,
    manifest.bundle.sha256,
    'bundle.sha256',
    'the bundle',
    maxPackageBytes,
  );
  String? iconHash;
  if (declaredIcon != null) {
    iconHash = await _checkFile(
      stagedIcon!.path,
      declaredIcon.sha256,
      'icon.sha256',
      'the icon',
      maxIconBytes,
    );
  }
  return PackageHashes(bundle: bundleHash, icon: iconHash);
}

Future<String> _checkFile(
  String path,
  String declared,
  String field,
  String what,
  int maxBytes,
) async {
  if (!isSha256Hex(declared)) {
    throw PackageException.single(
      PackageError(
        PackageErrorCode.manifestInvalidField,
        field: field,
        detail: 'expected 64 lowercase hexadecimal digits',
      ),
    );
  }
  final actual = await sha256OfFile(path, maxBytes: maxBytes);
  if (!constantTimeEquals(actual, declared)) {
    throw PackageException.single(
      PackageError(
        PackageErrorCode.packageHashMismatch,
        field: field,
        detail: '$what does not match the SHA-256 its manifest declares',
      ),
    );
  }
  return actual;
}
