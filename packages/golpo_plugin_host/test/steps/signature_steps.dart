/// Steps for the integrity and signature scenarios of
/// `features/plugin-package/` (task 1.8 of add-plugin-runtime). Packages are
/// built and signed with the test-only signing helper, read with the real
/// [ArchiveReader] and checked with the real [PackageVerifier].
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/package_archive.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';
import 'unpacked_steps.dart';

const _entriesKey = 'signatureEntries';
const _signerKey = 'signatureSigner';
const _verifiedKey = 'verifiedPackage';
const _trustKey = 'signerTrust';
const _offlineKey = 'deviceOffline';
const _clientsKey = 'httpClientsCreated';

/// Fails (and counts) every attempt to open an HTTP client, so a scenario
/// that claims to need no network proves it by running under this override.
final class _OfflineOverrides extends HttpOverrides {
  _OfflineOverrides(this.attempts);

  final List<String> attempts;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts.add('HttpClient');
    throw StateError('The device is offline: no HttpClient may be created');
  }
}

List<ZipEntry> _entries(ScenarioContext ctx) {
  final entries = ctx[_entriesKey];
  if (entries is! List<ZipEntry>) {
    throw StateError('No package yet: start with a "Given a package" step');
  }
  return entries;
}

void _requireBundleHashField(Object? field) {
  if (field != 'bundle.sha256') {
    throw StateError('Only "bundle.sha256" is supported, got "$field"');
  }
}

Map<String, Object?> _manifest(List<ZipEntry> entries) => jsonDecode(
  utf8.decode(entries.firstWhere((e) => e.name == 'manifest.json').data),
) as Map<String, Object?>;

List<ZipEntry> _withManifestText(List<ZipEntry> entries, String text) => [
  for (final e in entries)
    e.name == 'manifest.json' ? ZipEntry(e.name, utf8.encode(text)) : e,
];

/// Object members in reverse order at every level.
Object? _reversed(Object? v) => switch (v) {
  final Map<String, Object?> m => {
    for (final k in m.keys.toList().reversed) k: _reversed(m[k]),
  },
  final List<Object?> l => [for (final x in l) _reversed(x)],
  _ => v,
};

/// Stages the scenario's package and verifies it against a keyring holding
/// the scenario's signer (if any) as a first-party key.
Future<void> _verify(ScenarioContext ctx) async {
  // An unpacked package is verified through its own staging (1.15).
  if (isUnpackedScenario(ctx)) return stageUnpackedPackage(ctx);
  if (ctx[_offlineKey] != true) return _verifyNow(ctx);
  // Offline: the whole pipeline runs under an override that rejects any
  // attempt to create an HTTP client; the attempts are asserted afterwards.
  final attempts = <String>[];
  ctx[_clientsKey] = attempts;
  await HttpOverrides.runWithHttpOverrides(
    () => _verifyNow(ctx),
    _OfflineOverrides(attempts),
  );
}

Future<void> _verifyNow(ScenarioContext ctx) async {
  final scratch = Directory.systemTemp.createTempSync('golpo_bdd_verify_');
  try {
    final signer = ctx[_signerKey];
    final keyring = signer is TestSigningKey
        ? InMemoryKeyring([
            KeyringEntry(
              signer.key,
              ctx[_trustKey] as TrustLevel? ?? TrustLevel.firstParty,
            ),
          ])
        : InMemoryKeyring.empty();
    try {
      // Read from a file, as an offered package file is.
      final file = File('${scratch.path}/package.golpo')
        ..writeAsBytesSync(buildZip(_entries(ctx)));
      final staged = await ArchiveReader(
        stagingBase: Directory('${scratch.path}/staging')..createSync(),
      ).readFile(file);
      final verified = await PackageVerifier(keyring: keyring).verify(staged);
      ctx
        ..[_verifiedKey] = verified
        ..['errors'] = const <PackageError>[];
    } on PackageException catch (e) {
      ctx
        ..[_verifiedKey] = null
        ..['errors'] = e.errors;
    }
  } finally {
    scratch.deleteSync(recursive: true);
  }
}

VerifiedPackage _verified(ScenarioContext ctx) {
  final verified = ctx[_verifiedKey];
  if (verified is! VerifiedPackage) {
    throw StateError('The package was rejected: ${ctx['errors']}');
  }
  return verified;
}

void registerSignatureSteps(StepRegistry registry) {
  registry
    ..define('a package whose bundle hashes to the manifest\'s {string}', (
      ctx,
      args,
    ) async {
      _requireBundleHashField(args[0]);
      ctx[_entriesKey] = await signedPackageEntries(null);
    })
    ..define('a package whose bundle has one byte changed after {string} was '
        'computed', (ctx, args) async {
      _requireBundleHashField(args[0]);
      final bundle = utf8.encode(bundleSource);
      ctx[_entriesKey] = await signedPackageEntries(
        null,
        bundle: bundle,
        storedBundle: [...bundle]..[0] ^= 0x01,
      );
    })
    ..define('a package signed by a publisher key the host knows', (
      ctx,
      args,
    ) async {
      final signer = await TestSigningKey.fromLabel('bdd publisher key');
      ctx
        ..[_signerKey] = signer
        ..[_entriesKey] = await signedPackageEntries(signer);
    })
    ..define('the device is offline', (ctx, args) {
      ctx[_offlineKey] = true;
    })
    // The key pair is generated here, so the key can only be known to the
    // host through the keyring injected into the verifier, never from the
    // network or a fixture list.
    ..define('a plugin package file signed by a key already on device', (
      ctx,
      args,
    ) async {
      final signer = await TestSigningKey.generate();
      ctx
        ..[_signerKey] = signer
        ..[_trustKey] = TrustLevel.unverified
        ..[_entriesKey] = await signedPackageEntries(signer);
    })
    ..define('the host validates the package', (ctx, args) => _verify(ctx))
    ..define('validation completes and reports the package as valid with its '
        'publisher', (ctx, args) {
      final signer = ctx[_signerKey];
      if (signer is! TestSigningKey) throw StateError('No signer in scenario');
      final verified = _verified(ctx);
      final trust = verified.trust;
      if (trust is! PublisherSigned ||
          !trust.knownKey ||
          trust.publisherKey != signer.key) {
        throw StateError('Expected a package by the on-device key: $trust');
      }
      if (verified.hashes.bundle != verified.manifest.bundle.sha256) {
        throw StateError('Bundle hash does not match the manifest');
      }
      if (ctx[_offlineKey] == true) {
        final attempts = ctx[_clientsKey];
        if (attempts is! List<String> || attempts.isNotEmpty) {
          throw StateError('Network was used while offline: $attempts');
        }
      }
    })
    ..define('the manifest is altered after signing', (ctx, args) {
      final entries = _entries(ctx);
      final manifest = _manifest(entries)
        ..['description'] = 'Altered after signing.';
      ctx[_entriesKey] = _withManifestText(entries, jsonEncode(manifest));
    })
    ..define('the manifest\'s keys are reordered without changing values', (
      ctx,
      args,
    ) {
      final entries = _entries(ctx);
      final manifest = _manifest(entries);
      final reordered = const JsonEncoder.withIndent('  ')
          .convert(_reversed(manifest));
      if (reordered == jsonEncode(manifest)) {
        throw StateError('Reordering did not change the manifest text');
      }
      ctx[_entriesKey] = _withManifestText(entries, reordered);
    })
    ..define('the host checks the bundle hash', (ctx, args) => _verify(ctx))
    ..define('the host verifies the signature', (ctx, args) => _verify(ctx))
    ..define('integrity validation passes', (ctx, args) {
      final verified = _verified(ctx);
      final declared = verified.manifest.bundle.sha256;
      if (verified.hashes.bundle != declared) {
        throw StateError('Bundle hash ${verified.hashes.bundle} != $declared');
      }
    })
    ..define('the package is attributed to that publisher', (ctx, args) {
      final signer = ctx[_signerKey];
      if (signer is! TestSigningKey) throw StateError('No signer in scenario');
      final trust = _verified(ctx).trust;
      if (trust is Unsigned || trust.publisherKey != signer.key) {
        throw StateError(
          'Expected a package signed by ${signer.keyId}: $trust',
        );
      }
    })
    // Generic: plugin code reaches the runtime only through a verified
    // package, and the verifier only hashes the bundle. A rejection
    // therefore means the bundle was never handed on to be parsed.
    ..define('the host does not parse the bundle', (ctx, args) {
      final errors = ctx['errors'];
      if (errors is! List<PackageError> || errors.isEmpty) {
        throw StateError('The package was not rejected');
      }
      if (ctx[_verifiedKey] != null) {
        throw StateError('A verified package was produced');
      }
    });
}
