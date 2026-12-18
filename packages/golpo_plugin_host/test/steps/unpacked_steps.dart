/// Steps for the unpacked-form scenarios of `features/plugin-package/`
/// (tasks 1.14 and 1.15 of add-plugin-runtime): a fake web host serves the
/// files, the real [UnpackedSource] stages them into a scratch directory per
/// scenario and the real [UnpackedPackageValidator] validates what was
/// staged, as the host does before anything else sees the package. The
/// archive steps' "the package proceeds to manifest validation" and
/// "... naming {string}" read the same context keys (`staged`, `errors`,
/// `leftovers`, `scratch`); the signature steps' "the host verifies the
/// signature", "the package is attributed to that publisher" and "the host
/// does not parse the bundle", and the API step "compatibility is checked",
/// run [stageUnpackedPackage] for an unpacked scenario and read
/// `verifiedPackage`, `signatureSigner`, `signerTrust` and `host`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/package_archive.dart';
import '../support/package_signer.dart';
import '../support/unpacked_host.dart';
import '../support/zip_builder.dart';
import 'store_safe_steps.dart'
    show isStoreSafeScenario, offerUnpackedInSafeMode;

/// Every unpacked phrase this file defines (the stub list of
/// `plugin_package_steps.dart` must not repeat them).
const unpackedStepPhrases = <String>[
  'a manifest at {string} that names the bundle {string}',
  'an unpacked package directory with files:',
  'an unpacked package signed by a publisher key the host knows',
  'an unpacked package whose bundle response grows past the 5 MB budget',
  'an unpacked package whose manifest and bundle download',
  'an unpacked package whose downloaded bundle differs from the manifest\'s {string}',
  'an unpacked package whose manifest declares apiVersion {string}',
  'an unpacked package whose manifest has no {string}',
  'an unpacked package whose manifest response exceeds 256 KB',
  'nothing is staged',
  'the bundle cannot be found beside it',
  'the files are staged as an archive would be',
  'the host aborts with error {string}',
  'the host fails with error {string}',
  'the host fetches nothing from {string}',
  'the host fetches {string}',
  'the host resolves the bundle',
  'the host stages the unpacked package',
  'the install fails with error {string}',
  'the package is not shown as unverified',
  'the request for {string} answers HTTP 503',
  'the request for {string} answers not found',
  'the request for {string} times out',
];

/// [phrase], which must be listed in [unpackedStepPhrases].
String _p(String phrase) {
  if (!unpackedStepPhrases.contains(phrase)) {
    throw StateError('Unlisted unpacked step: $phrase');
  }
  return phrase;
}

/// Whether the scenario's package is an unpacked one (served by a fake
/// host), so the shared verification steps stage and validate it here.
bool isUnpackedScenario(ScenarioContext ctx) =>
    ctx['unpackedHost'] is FakeUnpackedHost;

/// Stages the scenario's unpacked package and validates it, recording the
/// outcome (see [_stage]); the staged files are removed afterwards, the
/// verified package stays in the context.
Future<void> stageUnpackedPackage(ScenarioContext ctx) async {
  await _stage(ctx);
  ctx['staged'] = null;
  _cleanUp(ctx);
}

const _verifiedKey = 'verifiedPackage';
const _signerKey = 'signatureSigner';
const _trustKey = 'signerTrust';

void _registerValidationSteps(StepRegistry registry) {
  registry
    ..define(_p('an unpacked package whose manifest has no {string}'), (
      ctx,
      args,
    ) {
      if (args[0] != 'bundle.sha256') {
        throw StateError('Only "bundle.sha256" is supported, got ${args[0]}');
      }
      final files = _defaultFiles(withSignature: false);
      final manifest = jsonDecode(
        utf8.decode(files['manifest.json']!),
      ) as Map<String, Object?>;
      (manifest['bundle']! as Map<String, Object?>).remove('sha256');
      files['manifest.json'] = utf8.encode(jsonEncode(manifest));
      ctx['unpackedHost'] = FakeUnpackedHost.beside(files);
    })
    ..define(
      _p(
        'an unpacked package whose downloaded bundle differs from the '
        'manifest\'s {string}',
      ),
      (ctx, args) {
        if (args[0] != 'bundle.sha256') {
          throw StateError('Only "bundle.sha256" is supported, got ${args[0]}');
        }
        final files = _defaultFiles(withSignature: false);
        // One byte differs from the bytes the manifest's hash was made of.
        files['plugin.js'] = [...files['plugin.js']!]..[0] ^= 0x01;
        ctx['unpackedHost'] = FakeUnpackedHost.beside(files);
      },
    )
    ..define(
      _p('an unpacked package signed by a publisher key the host knows'),
      (ctx, args) async {
        // Generated here, so the host can know it only through the keyring
        // the scenario injects.
        final signer = await TestSigningKey.generate();
        ctx
          ..[_signerKey] = signer
          ..['unpackedHost'] = FakeUnpackedHost.beside({
            for (final e in await signedPackageEntries(signer)) e.name: e.data,
          });
      },
    )
    ..define(
      _p('an unpacked package whose manifest declares apiVersion {string}'),
      (ctx, args) async {
        final version = args[0]! as String;
        if (ApiVersion.tryParse(version) == null) {
          throw StateError('Not an API version: $version');
        }
        ctx['unpackedHost'] = FakeUnpackedHost.beside({
          for (final e in await signedPackageEntries(
            null,
            overrides: {'apiVersion': version},
          ))
            e.name: e.data,
        });
      },
    )
    ..define(_p('the host fails with error {string}'), (ctx, args) {
      final code = args[0]! as String;
      final errors = ctx['errors'];
      if (errors is! List<PackageError> || errors.isEmpty) {
        throw StateError('The host did not fail');
      }
      if (errors.first.codeName != code || ctx[_verifiedKey] != null) {
        throw StateError('Expected $code, got $errors');
      }
    });
}

/// The signature-fetch steps (task 1.19): the fake host answers one file
/// the way the package fetcher reports an HTTP outcome to the adapter (the
/// HTTP-level mapping itself is proven by
/// `test/install/signature_fetch_test.dart` against the loopback server).
void _registerSignatureFetchSteps(StepRegistry registry) {
  void answer(ScenarioContext ctx, String name, FakeAnswer answer) {
    final url = ctx['manifestUrl'];
    final host = _host(ctx);
    host.answers[host.beside(name, manifestUrl: url is Uri ? url : null)] =
        answer;
  }

  registry
    ..define(_p('an unpacked package whose manifest and bundle download'), (
      ctx,
      args,
    ) async {
      // A signed package, so the signature request is the only thing that
      // can make it look unsigned.
      final signer = await TestSigningKey.fromLabel('bdd signature fetch key');
      final files = {
        for (final e in await signedPackageEntries(signer, withIcon: false))
          e.name: e.data,
      };
      ctx
        ..['unpackedFiles'] = files
        ..['unpackedHost'] = FakeUnpackedHost.beside(files);
    })
    ..define(_p('the request for {string} answers not found'), (ctx, args) {
      answer(
        ctx,
        args[0]! as String,
        (url) async => const FileNotFound(detail: 'HTTP 404'),
      );
    })
    ..define(_p('the request for {string} times out'), (ctx, args) {
      answer(
        ctx,
        args[0]! as String,
        serveFailure(UnpackedFetchFailure.timeout),
      );
    })
    ..define(_p('the request for {string} answers HTTP 503'), (ctx, args) {
      answer(
        ctx,
        args[0]! as String,
        (url) async => const FetchFailed(
          UnpackedFetchFailure.httpStatus,
          detail: 'example.org answered 503',
        ),
      );
    })
    ..define(_p('the install fails with error {string}'), (ctx, args) {
      final code = args[0]! as String;
      if (PackageErrorCode.fromCode(code) == null) {
        throw StateError('Unknown package error code $code');
      }
      final errors = ctx['errors'];
      if (errors is! List<PackageError> || errors.isEmpty) {
        throw StateError('The install did not fail');
      }
      if (errors.first.codeName != code ||
          ctx['staged'] != null ||
          ctx[_verifiedKey] != null) {
        throw StateError('Expected $code, got $errors');
      }
    })
    ..define(_p('the package is not shown as unverified'), (ctx, args) {
      // Nothing reached trust classification: no staged or verified package
      // and no trust level, only the refusal.
      final errors = ctx['errors'];
      if (errors is! List<PackageError> || errors.isEmpty) {
        throw StateError('The package was not refused');
      }
      if (ctx['staged'] != null ||
          ctx[_verifiedKey] != null ||
          ctx['trustLevel'] != null) {
        throw StateError('The package went on to trust: ${ctx['trustLevel']}');
      }
      if (errors.any((e) => e.code == PackageErrorCode.packageBadSignature)) {
        throw StateError('Refused as badly signed, not unavailable: $errors');
      }
    });
}

void registerUnpackedSteps(StepRegistry registry) {
  _registerValidationSteps(registry);
  _registerSignatureFetchSteps(registry);
  registry
    ..define(_p('a manifest at {string} that names the bundle {string}'), (
      ctx,
      args,
    ) {
      final url = Uri.parse(args[0]! as String);
      final name = args[1]! as String;
      final bundle = utf8.encode(bundleSource);
      final host = FakeUnpackedHost()
        ..answers[url] = serveBytes(
          manifestBytes(bundleName: name, bundle: bundle),
        );
      // Whatever the name points to is served, so only the adapter's rule
      // keeps it from being fetched.
      final target = Uri.tryParse(name);
      if (target != null) {
        host.answers[url.resolveUri(target)] = serveBytes(bundle);
      }
      ctx
        ..['manifestUrl'] = url
        ..['bundleUrl'] = target == null ? null : url.resolveUri(target)
        ..['unpackedHost'] = host;
    })
    ..define(_p('an unpacked package directory with files:'), (
      ctx,
      args,
    ) async {
      final names = [for (final row in ctx.table ?? <List<String>>[]) row[0]];
      final bundleName = names.firstWhere(
        (n) => n.endsWith('.js'),
        orElse: () => throw StateError('The table names no .js bundle'),
      );
      final iconName = names.where((n) => n.startsWith('icon.')).firstOrNull;
      final bundle = utf8.encode(bundleSource);
      // A listed signature is a real one (by a key the host does not know),
      // so the package also passes validation after staging.
      final signer = names.contains(signatureEntryName)
          ? await TestSigningKey.fromLabel('bdd unpacked directory key')
          : null;
      final manifest = manifestBytes(
        bundleName: bundleName,
        bundle: bundle,
        iconName: iconName,
        overrides: {'keyId': ?signer?.keyId},
      );
      final signature = await signer?.signatureFileFor(
        jsonDecode(utf8.decode(manifest)) as Map<String, Object?>,
      );
      final files = <String, List<int>>{
        for (final name in names)
          name: switch (name) {
            'manifest.json' => manifest,
            'signature' => signature!,
            _ when name == bundleName => bundle,
            _ when name == iconName => pngIcon,
            _ => utf8.encode('content of $name'),
          },
      };
      ctx
        ..['unpackedFiles'] = files
        ..['unpackedHost'] = FakeUnpackedHost.beside(files);
    })
    ..define(
      _p(
        'an unpacked package whose bundle response grows past the 5 MB budget',
      ),
      (ctx, args) {
        final host = FakeUnpackedHost.beside(_defaultFiles());
        host.answers[host.beside('plugin.js')] = serveEndless();
        ctx['unpackedHost'] = host;
      },
    )
    ..define(_p('an unpacked package whose manifest response exceeds 256 KB'), (
      ctx,
      args,
    ) {
      final files = _defaultFiles();
      final manifest = files['manifest.json']!;
      // The same JSON, padded with whitespace to one byte over 256 KB.
      files['manifest.json'] = Uint8List.fromList([
        manifest.first,
        ...List<int>.filled(maxManifestBytes + 1 - manifest.length, 0x20),
        ...manifest.skip(1),
      ]);
      ctx['unpackedHost'] = FakeUnpackedHost.beside(files);
    })
    ..define(_p('nothing is staged'), (ctx, args) {
      // Generic: whichever step staged (or refused) the package recorded
      // what was left in its staging base under `leftovers`.
      final leftovers = ctx['leftovers'];
      if (leftovers is! List<String>) {
        throw StateError('Nothing was staged or refused yet');
      }
      if (leftovers.isNotEmpty || ctx['staged'] != null) {
        throw StateError('Staging was not cleaned up: $leftovers');
      }
    })
    ..define(_p('the bundle cannot be found beside it'), (ctx, args) {
      final url = ctx['bundleUrl'];
      if (url is! Uri) throw StateError('No bundle is named yet');
      _host(ctx).answers.remove(url);
    })
    ..define(_p('the files are staged as an archive would be'), (
      ctx,
      args,
    ) async {
      final staged = ctx['staged'];
      if (staged is! StagedPackage) {
        throw StateError('The package was rejected: ${ctx['errors']}');
      }
      final files = ctx['unpackedFiles']! as Map<String, List<int>>;
      final scratch = ctx['scratch']! as Directory;
      final archiveBase = Directory('${scratch.path}/archive')..createSync();
      final archive = await ArchiveReader(stagingBase: archiveBase).readBytes(
        buildZip([
          for (final f in staged.files) ZipEntry(f.name, files[f.name]!),
        ]),
      );
      final expected = await _shape(archive);
      final actual = await _shape(staged);
      await archive.discard();
      if (jsonEncode(actual) != jsonEncode(expected)) {
        throw StateError(
          'Unpacked staging differs from the archive:\n$actual\n$expected',
        );
      }
    })
    ..define(_p('the host aborts with error {string}'), (ctx, args) {
      final code = args[0]! as String;
      final errors = ctx['errors'];
      if (errors is! List<PackageError> || errors.isEmpty) {
        throw StateError('The package was not refused');
      }
      if (errors.first.codeName != code) {
        throw StateError('Expected $code, got $errors');
      }
    })
    ..define(_p('the host fetches nothing from {string}'), (ctx, args) {
      final host = args[0]! as String;
      final hit = _host(ctx).requested.where((u) => u.host == host).toList();
      if (hit.isNotEmpty) throw StateError('Requested from $host: $hit');
    })
    ..define(_p('the host fetches {string}'), (ctx, args) {
      final url = Uri.parse(args[0]! as String);
      final requested = _host(ctx).requested;
      if (!requested.contains(url)) {
        throw StateError('$url was not requested: $requested');
      }
    })
    ..define(_p('the host resolves the bundle'), (ctx, args) async {
      await _stage(ctx);
      // Only the requests and the outcome matter here.
      final staged = ctx['staged'];
      if (staged is StagedPackage) await staged.discard();
      ctx['staged'] = null;
      _cleanUp(ctx);
    })
    ..define(
      _p('the host stages the unpacked package'),
      (ctx, args) => _stage(ctx),
    );
}

Map<String, List<int>> _defaultFiles({bool withSignature = true}) => {
  for (final e in packageEntries(withSignature: withSignature)) e.name: e.data,
};

FakeUnpackedHost _host(ScenarioContext ctx) {
  final host = ctx['unpackedHost'];
  if (host is! FakeUnpackedHost) throw StateError('No unpacked package yet');
  return host;
}

/// Stages from the scenario's host into a fresh scratch directory, validates
/// what was staged with [UnpackedPackageValidator] (the scenario's signer,
/// if any, in the keyring with `signerTrust`, default first-party; the
/// scenario's host API, if any) and records the outcome, the way "the host
/// reads the archive" does: `staged` and `verifiedPackage` when accepted,
/// `errors` when refused by either step.
Future<void> _stage(ScenarioContext ctx) async {
  if (isStoreSafeScenario(ctx)) return offerUnpackedInSafeMode(ctx);
  final scratch = Directory.systemTemp.createTempSync('golpo_bdd_unpacked_');
  final base = Directory('${scratch.path}/staging')..createSync();
  ctx
    ..['scratch'] = scratch
    ..['stagingBase'] = base
    ..['staged'] = null
    ..[_verifiedKey] = null;
  final url = ctx['manifestUrl'];
  final signer = ctx[_signerKey];
  final host = ctx['host'];
  final validator = UnpackedPackageValidator(
    keyring: signer is TestSigningKey
        ? InMemoryKeyring([
            KeyringEntry(
              signer.key,
              ctx[_trustKey] as TrustLevel? ?? TrustLevel.firstParty,
            ),
          ])
        : InMemoryKeyring.empty(),
    hostApi: host is HostApiSupport ? host : hostSupportedApi,
  );
  try {
    final staged = await UnpackedSource(
      stagingBase: base,
      fetcher: _host(ctx),
    ).stage(url is Uri ? url : testManifestUrl);
    final validated = await validator.validate(staged);
    ctx
      ..['staged'] = staged
      ..[_verifiedKey] = validated.package
      ..['errors'] = const <PackageError>[];
  } on PackageException catch (e) {
    ctx['errors'] = e.errors;
  }
  ctx['leftovers'] = [
    for (final e in base.listSync()) e.path.substring(base.path.length),
  ];
  if (ctx['staged'] == null) _cleanUp(ctx);
}

Future<List<Object>> _shape(StagedPackage staged) async => [
  for (final f in staged.files)
    [
      f.role.name,
      f.name,
      f.size,
      f.sha256,
      base64.encode(await File(f.path).readAsBytes()),
    ],
  base64.encode(staged.manifestBytes),
];

void _cleanUp(ScenarioContext ctx) {
  final scratch = ctx['scratch'];
  if (scratch is Directory && scratch.existsSync()) {
    scratch.deleteSync(recursive: true);
  }
}
