/// Steps for the trust scenarios of `features/plugin-package/` (task 5.2 of
/// add-plugin-runtime): a staged package is verified with the real
/// [PackageVerifier] against the shipped first-party key file and classified
/// with [classifyPackageTrust].
library;

import 'dart:io';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/zip_builder.dart';

const _trustLevelKey = 'trustLevel';

/// The shipped first-party key file, read from disk (the suite runs with the
/// package or the repository root as working directory).
FirstPartyKeys _shippedKeys() {
  final file =
      [
        File(firstPartyKeysAssetPath),
        File('packages/golpo_plugin_host/$firstPartyKeysAssetPath'),
      ].firstWhere(
        (f) => f.existsSync(),
        orElse: () => throw StateError('$firstPartyKeysAssetPath not found'),
      );
  return FirstPartyKeys.parse(file.readAsBytesSync(), productBuild: false);
}

void registerTrustSteps(StepRegistry registry) {
  registry
    ..define('the archive has no signature file', (ctx, args) {
      final entries = ctx['archiveEntries'];
      if (entries is! List<ZipEntry>) {
        throw StateError('No archive yet: start with "a well-formed archive"');
      }
      ctx['archiveEntries'] = [
        for (final e in entries)
          if (e.name != 'signature') e,
      ];
    })
    ..define('the package is treated as unsigned', (ctx, args) async {
      final staged = ctx['staged'];
      if (staged is! StagedPackage) {
        throw StateError('The package was not staged: ${ctx['errors']}');
      }
      final keys = _shippedKeys();
      try {
        final verified = await PackageVerifier(keyring: keys.keyring)
            .verify(staged);
        if (verified.trust is! Unsigned) {
          throw StateError('Expected an unsigned package: ${verified.trust}');
        }
        ctx[_trustLevelKey] = classifyPackageTrust(verified.trust, keys);
      } on PackageException catch (e) {
        throw StateError('The unsigned package was refused: ${e.errors}');
      } finally {
        final scratch = ctx['scratch'];
        if (scratch is Directory && scratch.existsSync()) {
          scratch.deleteSync(recursive: true);
        }
      }
    })
    ..define(
      'it can only be installed as unverified, outside App Store-safe mode',
      (ctx, args) => _expectOnlyUnverified(ctx),
    )
    // The unpacked form (task 1.19) exists only outside App Store-safe mode,
    // so the same check applies.
    ..define(
      'it can only be installed as unverified',
      (ctx, args) => _expectOnlyUnverified(ctx),
    );
}

void _expectOnlyUnverified(ScenarioContext ctx) {
  final level = ctx[_trustLevelKey];
  if (level != TrustLevel.unverified) {
    throw StateError('Expected trust unverified, got $level');
  }
  if (isTrustAllowed(TrustLevel.unverified, storeSafe: true)) {
    throw StateError('App Store-safe mode allows unverified packages');
  }
  if (!isTrustAllowed(TrustLevel.unverified, storeSafe: false)) {
    throw StateError('Unverified packages are refused outside safe mode');
  }
}
