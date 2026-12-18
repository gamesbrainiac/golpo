/// Steps for the manifest-link, manifest-file and manifest-release
/// scenarios of `features/plugin-management/manifest_link.feature`
/// (task PLG-522).
///
/// The manifest-file steps are real (task PLG-525): the shared manifest and
/// the picked bundle bytes go through a [ManifestFileSource].
///
/// The manifest-link steps are real (task PLG-523): the fake release server
/// serves an unsigned `manifest.json` and the bundle beside it, and "the
/// user installs from the manifest link {string}" runs the real
/// [PluginInstaller] with a [ManifestLinkSource] over the real
/// [PackageFetcher] on a scratch root and an in-memory database. Its consent
/// hook records the request and declines, so nothing is committed. It
/// records `installOutcome`, `installStages`, `consentRequests` and
/// `leftovers` like the package-URL steps, so the shared steps ("the
/// install is refused with the message {string}", "nothing is staged", "no
/// request is made to {string}") read them.
///
/// The manifest-release steps and the update-source steps are real (task
/// PLG-524): the fake server serves a GitHub-style latest release whose
/// assets are `manifest.json` and the bundle (with or without a `.golpo`
/// asset), and the repository install runs through the steps of
/// `release_server_steps.dart`.
///
/// The unverified-warning steps are real (task PLG-526): "the manifest link
/// has no signature" makes the server answer 404 for the `signature` beside
/// the served manifest, and "the consent request carries the warning
/// {string}" checks the recorded request is unverified, unsigned and shows
/// [ConsentRequest.unverifiedWarning]. Every other phrase throws
/// [UnimplementedError] until PLG-527 makes it real.
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/link_update_rig.dart';
import '../support/package_archive.dart' show bundleSource, manifestBytes;
import '../support/package_signer.dart';
import 'release_server_steps.dart' show releaseServer;

const _manifestLinkSteps = <String>[
  'no manifest link, manifest file or manifest-release entry point is offered',
];

/// Registers the manifest-link steps: the real manifest-link ones and the
/// stubs of the later tasks.
void registerManifestLinkSteps(StepRegistry registry) {
  for (final step in _manifestLinkSteps) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
  _registerManifestReleaseSteps(registry);
  registry
    ..define(
      'a manifest.json shared to the app that names the bundle {string}',
      (ctx, args) {
        // The manifest hashes the fixture bundle; the pick steps choose bytes.
        ctx['sharedManifest'] = manifestBytes(bundleName: args[0]! as String);
      },
    )
    ..define(
      "the user picks the bundle file {string} that matches the manifest's "
      'hash',
      (ctx, args) => _pickBundle(ctx, utf8.encode(bundleSource)),
    )
    ..define(
      "the user picks a bundle file that does not match the manifest's hash",
      (ctx, args) => _pickBundle(ctx, utf8.encode('// swapped\n')),
    )
    ..define('the host validates the manifest and bundle pair', (ctx, args) {
      final outcome = ctx['installOutcome'];
      final stages = ctx['installStages'];
      if (outcome is InstallRefused ||
          stages is! List<InstallStage> ||
          !stages.contains(InstallStage.validating) ||
          !stages.contains(InstallStage.trust)) {
        throw StateError('The pair was not validated: $outcome');
      }
    })
    ..define('no way to install it is offered', (ctx, args) {
      // A refused install asks no consent, so there is nothing to accept.
      final outcome = ctx['installOutcome'];
      final asked = ctx['consentRequests'];
      if (outcome is! InstallRefused || asked is! List || asked.isNotEmpty) {
        throw StateError('A way to install was offered: $outcome');
      }
    })
    ..define(
      'the fake release server serves the manifest {string} with the bundle '
      '{string} beside it matching its hash',
      (ctx, args) async {
        ctx['servedManifest'] = args[0]! as String;
        (await releaseServer(ctx))
            .serveManifest(args[0]! as String, bundleName: args[1]! as String);
      },
    )
    ..define('the manifest link has no signature', (ctx, args) async {
      final manifest = ctx['servedManifest'];
      if (manifest is! String) throw StateError('No manifest is served');
      final signature = Uri.parse(manifest).resolve('signature').toString();
      (await releaseServer(ctx)).harness.on(signature, (r) {
        r.response.statusCode = HttpStatus.notFound;
        return r.response.close();
      });
    })
    ..define('the consent request carries the warning {string}', (ctx, args) {
      final asked = ctx['consentRequests'];
      if (asked is! List<ConsentRequest> || asked.length != 1) {
        throw StateError('No consent was asked: ${ctx['installOutcome']}');
      }
      final request = asked.single;
      if (!request.isUnverified ||
          request.signerKeyId != null ||
          ConsentRequest.unverifiedWarning != args[0]) {
        throw StateError('The unverified warning is not shown: $request');
      }
    })
    ..define(
      'the fake release server serves the manifest {string} whose bundle '
      '{string} is not found beside it',
      (ctx, args) async => (await releaseServer(ctx)).serveManifest(
        args[0]! as String,
        bundleName: args[1]! as String,
        serveBundle: false,
      ),
    )
    ..define(
      'the fake release server serves the manifest {string} that names a '
      'bundle on the host {string}',
      (ctx, args) async => (await releaseServer(ctx)).serveManifest(
        args[0]! as String,
        // Served too, so only the host's rule keeps it from being fetched.
        bundleName: 'https://${args[1]}/plugin.js',
      ),
    )
    ..define('the user installs from the manifest link {string}', (
      ctx,
      args,
    ) async {
      final server = await releaseServer(ctx);
      ctx['manifestLink'] = args[0]! as String;
      await _install(
        ctx,
        ManifestLinkSource(args[0]! as String, fetcher: server.fetcher()),
      );
    })
    ..define(
      'the consent request states that Golpo will contact {string} to look '
      'for updates',
      (ctx, args) {
        final asked = ctx['consentRequests'];
        if (asked is! List<ConsentRequest> || asked.length != 1) {
          throw StateError('No consent was asked: ${ctx['installOutcome']}');
        }
        final request = asked.single;
        if (!request.disclosesUpdateChecks ||
            request.sourceKind != InstallSourceKind.url ||
            Uri.parse(request.sourceOrigin).host != args[0]) {
          throw StateError('No update check disclosed: $request');
        }
      },
    )
    ..define(
      "a later update check compares the manifest's version and applies the "
      'link update rules',
      (ctx, args) async {
        final link = ctx['manifestLink']! as String;
        final rig = await LinkUpdateRig.start();
        addTearDown(rig.close);
        final plugin = await rig.installFromManifestLink(link);
        if (!plugin.sourceUnpacked ||
            plugin.updateSource?.kind != InstallSourceKind.url ||
            plugin.updateSource?.value != link) {
          throw StateError('The manifest link was not stored: $plugin');
        }
        await rig.serveManifestFiles(link, version: '1.3.0');
        final found = await rig.checker.check(
          linkPluginId,
          trigger: UpdateCheckTrigger.byHand,
        );
        if (found is! UpdateAvailable || found.availableVersion != '1.3.0') {
          throw StateError('The newer manifest was not seen: $found');
        }
        // An unsigned plugin's update asks the full unverified consent.
        final consents = RecordedConsent();
        final outcome = await rig.checker.applyUpdate(
          linkPluginId,
          consent: consents.accept,
        );
        if (outcome is! Updated ||
            consents.requests.length != 1 ||
            (await rig.current()).version != '1.3.0') {
          throw StateError('The update was not applied: $outcome');
        }
      },
    )
    ..define('the host validates the unpacked package', (ctx, args) {
      final outcome = ctx['installOutcome'];
      final stages = ctx['installStages'];
      if (outcome is InstallRefused ||
          stages is! List<InstallStage> ||
          !stages.contains(InstallStage.validating) ||
          !stages.contains(InstallStage.trust)) {
        throw StateError('The unpacked package was not validated: $outcome');
      }
    })
    ..define('the install consent screen is shown for the unpacked package', (
      ctx,
      args,
    ) {
      final asked = ctx['consentRequests'];
      if (asked is! List<ConsentRequest> || asked.length != 1) {
        throw StateError('No consent was asked: ${ctx['installOutcome']}');
      }
      final request = asked.single;
      if (request.pluginId.isEmpty || request.sourceOrigin.isEmpty) {
        throw StateError('Unexpected consent request: $request');
      }
    });
}

/// Installs the shared manifest with the picked [bundle] bytes, as a local
/// manifest-file source.
Future<void> _pickBundle(ScenarioContext ctx, List<int> bundle) => _install(
  ctx,
  ManifestFileSource.bytes(
    manifest: ctx['sharedManifest']! as List<int>,
    bundle: bundle,
    manifestName: 'manifest.json',
  ),
);

/// Installs [source] through the real installer (see the library comment),
/// recording the outcome.
Future<void> _install(ScenarioContext ctx, InstallSource source) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final scratch = Directory.systemTemp.createTempSync('golpo_bdd_manifest_');
  addTearDown(() => scratch.deleteSync(recursive: true));
  final db = LibraryDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  for (final step in pluginLibraryFeature().steps) {
    await step.apply(_Migration(db));
  }
  final firstParty = await TestSigningKey.fromLabel(firstPartyLabel);
  final stages = <InstallStage>[];
  final consents = <ConsentRequest>[];
  final installer = PluginInstaller(
    db: db,
    trustStore: TrustStore(
      db,
      firstParty: FirstPartyKeys.of([firstParty.key], productBuild: false),
    ),
    root: scratch,
    storeSafe: false,
    onStage: (stage) async => stages.add(stage),
  );
  final outcome = await installer.install(
    source,
    consent: (request) async {
      consents.add(request);
      return ConsentDecision.decline;
    },
  );
  ctx
    ..['installOutcome'] = outcome
    ..['installStages'] = stages
    ..['consentRequests'] = consents
    ..['staged'] = null
    ..['leftovers'] = [
      for (final dir in [
        installer.layout.stagingDir,
        installer.layout.pluginsDir,
      ])
        if (dir.existsSync())
          for (final e in dir.listSync(recursive: true))
            e.path.substring(scratch.path.length),
    ];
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

/// The tag a release step serves, without its `v`.
String _manifestRelease(ScenarioContext ctx) =>
    ctx['manifestReleaseTag']! as String;

RepositoryAddress _address(String text) {
  final address = RepositoryAddress.tryParse(text);
  if (address == null) throw StateError('Not a repository address: $text');
  return address;
}

/// Serves the latest release [tag] of [text] with the asset names [names]
/// and, for [manifestName] when [serveManifest], its manifest and bundle at
/// the asset links; the `.golpo` asset (if any) holds the fixture package.
Future<void> _serveRelease(
  ScenarioContext ctx,
  String text,
  String tag, {
  required List<String> names,
  String bundleName = 'plugin.js',
  bool serveBundle = true,
}) async {
  final server = await releaseServer(ctx);
  final address = _address(text);
  ctx['repositoryAddress'] = text;
  ctx['manifestReleaseTag'] = tag;
  server.serveLatestRelease(
    address.owner,
    address.repo,
    tag: tag,
    assets: names,
  );
  final base = 'https://$fakeAssetHost/${address.owner}/${address.repo}/$tag';
  for (final name in names) {
    if (name.endsWith('.golpo')) {
      server.servePackage('$base/$name', 'unsigned-minimal');
    }
  }
  if (names.contains('manifest.json')) {
    // Served in every release that lists it, so only the resolver's
    // precedence or the missing bundle decides what happens.
    server.serveManifest(
      '$base/manifest.json',
      bundleName: bundleName,
      serveBundle: serveBundle,
    );
  }
}

void _registerManifestReleaseSteps(StepRegistry registry) {
  registry
    ..define(
      'the fake release server has the repository {string} whose latest '
      'release {string} has {string} and {string} but no ".golpo" asset',
      (ctx, args) => _serveRelease(
        ctx,
        args[0]! as String,
        args[1]! as String,
        names: [args[2]! as String, args[3]! as String],
        bundleName: args[3]! as String,
      ),
    )
    ..define(
      'the fake release server has the repository {string} whose latest '
      'release {string} has {string} but not the bundle it names',
      (ctx, args) => _serveRelease(
        ctx,
        args[0]! as String,
        args[1]! as String,
        names: [args[2]! as String],
        serveBundle: false,
      ),
    )
    ..define(
      'the fake release server has the repository {string} whose latest '
      'release {string} has a ".golpo" asset and also {string} and {string}',
      (ctx, args) => _serveRelease(
        ctx,
        args[0]! as String,
        args[1]! as String,
        names: ['store-plugin.golpo', args[2]! as String, args[3]! as String],
        bundleName: args[3]! as String,
      ),
    )
    ..define('the host validates the manifest and bundle assets as an unpacked '
        'package', (ctx, args) {
      final release = ctx['repoRelease'];
      final outcome = ctx['installOutcome'];
      final stages = ctx['installStages'];
      if (release is! RepositoryRelease ||
          !release.unpacked ||
          outcome is InstallRefused ||
          stages is! List<InstallStage> ||
          !stages.contains(InstallStage.validating) ||
          !stages.contains(InstallStage.trust)) {
        throw StateError('The release was not validated: $outcome');
      }
    })
    ..define('the host uses the ".golpo" asset', (ctx, args) {
      final release = ctx['repoRelease'];
      final outcome = ctx['installOutcome'];
      final stages = ctx['installStages'];
      if (release is! RepositoryRelease ||
          release.unpacked ||
          !release.assets.single.name.endsWith('.golpo') ||
          outcome is InstallRefused ||
          stages is! List<InstallStage> ||
          !stages.contains(InstallStage.validating)) {
        throw StateError('The .golpo asset was not used: $outcome');
      }
    })
    ..define("no request is made for the release's manifest.json", (
      ctx,
      args,
    ) async {
      final server = await releaseServer(ctx);
      final asked = [
        for (final r in server.requests)
          if (r.path.endsWith('/manifest.json') ||
              r.path.endsWith('/${_manifestRelease(ctx)}/plugin.js'))
            '${r.host}${r.path}',
      ];
      if (asked.isNotEmpty) {
        throw StateError('The manifest form was requested: $asked');
      }
    });
}
