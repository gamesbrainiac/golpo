/// Steps of the App Store-safe scenarios of the unpacked form (task PLG-527):
/// "App Store-safe mode is on", "an unpacked package is offered", "the
/// add-plugin sources are resolved", "the host refuses it with {string}" and
/// "no manifest link, manifest file or manifest-release entry point is
/// offered".
///
/// Safe mode is the installer's `storeSafe: true` (a caller can only tighten
/// the build's setting), so the scenarios run in the normal test build; the
/// compile-time guards themselves are proven by `test/install/
/// safe_mode_test.dart` run with `-DGOLPO_STORE_SAFE=true`. Every attempt
/// goes through the real [PluginInstaller] with sources over the fake
/// release server's fetcher, which records any request that reaches it.
///
/// "the add-plugin sources are resolved" is generic: it lists the source
/// kinds safe mode allows and tries each manifest-based entry point
/// (manifest link, manifest file, manifest release), recording the outcomes.
library;

import 'dart:convert' show utf8;
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:test/test.dart';

import '../support/package_archive.dart' show bundleSource, manifestBytes;
import '../support/package_signer.dart';
import 'release_server_steps.dart' show releaseServer;

const _link = 'https://cdn.example.org/p/manifest.json';

/// Registers the store-safe steps.
void registerStoreSafeSteps(StepRegistry registry) {
  registry
    ..define('App Store-safe mode is on', (ctx, args) {
      ctx['storeSafe'] = true;
    })
    ..define('an unpacked package is offered', (ctx, args) {
      ctx['offeredUnpacked'] = true;
    })
    ..define('the add-plugin sources are resolved', (ctx, args) async {
      final storeSafe = ctx['storeSafe'] == true;
      ctx['offeredKinds'] = {
        for (final kind in InstallSourceKind.values)
          if (isInstallSourceAllowed(kind, storeSafe: storeSafe)) kind,
      };
      final server = await releaseServer(ctx);
      final fetcher = server.fetcher();
      final release = RepositoryRelease(
        address: RepositoryAddress.tryParse(
          'https://github.com/acme/store-plugin',
        )!,
        tag: 'v1.0.0',
        assets: const [
          ReleaseAsset(
            name: 'manifest.json',
            url: 'https://cdn.example.org/r/manifest.json',
          ),
        ],
        unpacked: true,
      );
      final sources = <InstallSource>[
        ManifestLinkSource(_link, fetcher: fetcher),
        ManifestFileSource.bytes(
          manifest: manifestBytes(bundleName: 'plugin.js'),
          bundle: utf8.encode(bundleSource),
          manifestName: 'manifest.json',
        ),
        release.source(release.assets.single, fetcher),
      ];
      final outcomes = <InstallOutcome>[];
      for (final source in sources) {
        outcomes.add(await _attempt(ctx, source, storeSafe: storeSafe));
      }
      ctx['entryPointOutcomes'] = outcomes;
    })
    ..define('the host refuses it with {string}', (ctx, args) {
      final outcome = ctx['installOutcome'];
      if (outcome is! InstallRefused || outcome.userMessage != args[0]) {
        throw StateError('Expected the refusal ${args[0]}, got $outcome');
      }
    })
    ..define(
      'no manifest link, manifest file or manifest-release entry point is '
      'offered',
      (ctx, args) {
        final kinds = ctx['offeredKinds'];
        if (kinds is! Set<InstallSourceKind> ||
            kinds.length != 1 ||
            !kinds.contains(InstallSourceKind.bundled)) {
          throw StateError('Safe mode offers $kinds');
        }
        final outcomes = ctx['entryPointOutcomes'];
        if (outcomes is! List<InstallOutcome> ||
            outcomes.length != 3 ||
            outcomes.any((o) => o is! SourceNotAllowed)) {
          throw StateError('An entry point was not refused: $outcomes');
        }
      },
    );
}

/// Whether the scenario is run in App Store-safe mode.
bool isStoreSafeScenario(ScenarioContext ctx) => ctx['storeSafe'] == true;

/// Offers the scenario's unpacked package as a manifest link in safe mode
/// and records the outcome (see [_attempt]).
Future<void> offerUnpackedInSafeMode(ScenarioContext ctx) async {
  final server = await releaseServer(ctx);
  await _attempt(
    ctx,
    ManifestLinkSource(_link, fetcher: server.fetcher()),
    storeSafe: true,
  );
}

/// Installs [source] through the real installer on a scratch root in the
/// given mode, recording the outcome (see [_attempt]).
Future<InstallOutcome> attemptInstall(
  ScenarioContext ctx,
  InstallSource source, {
  required bool storeSafe,
}) => _attempt(ctx, source, storeSafe: storeSafe);

/// Installs [source] through the real installer on a scratch root, recording
/// `installOutcome`, the files left (`leftovers`) and no staged package.
Future<InstallOutcome> _attempt(
  ScenarioContext ctx,
  InstallSource source, {
  required bool storeSafe,
}) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final scratch = Directory.systemTemp.createTempSync('golpo_bdd_safe_');
  addTearDown(() => scratch.deleteSync(recursive: true));
  final db = LibraryDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  for (final step in pluginLibraryFeature().steps) {
    await step.apply(_Migration(db));
  }
  final firstParty = await TestSigningKey.fromLabel(firstPartyLabel);
  final installer = PluginInstaller(
    db: db,
    trustStore: TrustStore(
      db,
      firstParty: FirstPartyKeys.of([firstParty.key], productBuild: false),
    ),
    root: scratch,
    storeSafe: storeSafe,
  );
  final outcome = await installer.install(
    source,
    consent: (request) async => fail('consent must not be asked for $request'),
  );
  ctx
    ..['installOutcome'] = outcome
    ..['staged'] = null
    ..['leftovers'] = [
      for (final e in scratch.listSync(recursive: true))
        e.path.substring(scratch.path.length),
    ];
  return outcome;
}

final class _Migration implements MigrationContext {
  _Migration(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}
