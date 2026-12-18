/// Steps for the package download, repository install and link update
/// scenarios of `features/plugin-management/` (task PLG-514), run against
/// the loopback fake release server (`test/support/fake_release_server.dart`).
///
/// The package download steps are real (task PLG-515): "the user installs
/// from the package URL {string}" runs the real [PluginInstaller] on a
/// scratch root and an in-memory database with a [UrlPackageSource] over
/// the real [PackageFetcher], wired to the fake server. Its consent hook
/// records the request and declines, so nothing is committed. It records
/// `installOutcome`, `installStages`, `consentRequests` and `leftovers`
/// (what is left under the installer's `staging/` and `plugins/`, read by
/// "nothing is staged").
///
/// Every other phrase throws [UnimplementedError] until the task named on
/// its scenario (PLG-516, PLG-517, PLG-518, PLG-519, PLG-613) makes it real.
/// Existing steps ("nothing is staged", ...) are reused, not redefined.
library;

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:test/test.dart';

import '../support/fake_release_server.dart';
import '../support/package_signer.dart';

const _releaseServerSteps = <String>[
  'Retry is offered',
  'a package reached from the repository address {string}',
  'a plugin installed from a package file',
  'a plugin installed from the repository {string} at version {string}',
  'a signed plugin installed from the repository {string} at version {string}',
  'an unsigned plugin installed from the repository {string} at version {string}',
  'it states that Golpo will contact {string} to look for updates',
  "no request is made to the plugin's update source",
  'nothing is downloaded until the user chooses one',
  'the consent request is built for the install',
  'the consent screen names the repository {string} and the release version {string}',
  'the fake release server answers {string} with a web page',
  'the fake release server has the repository {string} whose latest release {string} has one {string} asset',
  'the fake release server has the repository {string} whose latest release {string} has the {string} assets {string} and {string}',
  'the fake release server has the repository {string} with no release',
  'the fake release server limits requests to the repository {string}',
  "the fake release server's latest release is signed by a different publisher key without a valid rotation statement",
  "the fake release server's latest release of that repository adds the network domain {string}",
  "the fake release server's latest release of that repository contains version {string}",
  'the full consent request is shown again with the warning {string}',
  'the host checks that plugin for updates',
  'the host downloads and validates that asset',
  'the host explains which kinds of link it accepts',
  'the host lists the packages {string} and {string} by file name',
  'the host looks up the update source of that plugin',
  'the host runs its update checks',
  'the host says the repository could not be checked right now',
  'the installed version is still {string}',
  'the plugin has no update source',
  'the plugin is reported as having an update available',
  'the plugin states that updates must be installed by hand',
  'the risk tick is required',
  'the user installs from the link {string}',
  'the user installs from the repository address {string}',
  'the user taps Update',
  'the user turns off {string} for that plugin',
];

/// Registers the release-server steps: the package download steps (real)
/// and the stubs of the later tasks.
void registerReleaseServerSteps(StepRegistry registry) {
  for (final step in _releaseServerSteps) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
  _registerPackageDownloadSteps(registry);
}

/// The fixture package the download scenarios serve (unsigned, so the
/// install reaches consent without any key set-up).
const _packageFixture = 'unsigned-minimal';

/// Where the redirected package finally lives.
const _assetUrl = 'https://$fakeAssetHost/releases/v1/store.golpo';

/// The scenario's fake release server, started on first use.
Future<FakeReleaseServer> releaseServer(ScenarioContext ctx) async {
  final existing = ctx['releaseServer'];
  if (existing is FakeReleaseServer) return existing;
  final server = await FakeReleaseServer.start();
  addTearDown(server.close);
  ctx['releaseServer'] = server;
  return server;
}

/// Records how the server answers "the package URL", which only the When
/// step names: it is applied to that URL before the install starts.
Future<void> _onPackageUrl(
  ScenarioContext ctx,
  void Function(FakeReleaseServer server, String url) setUp,
) async {
  final server = await releaseServer(ctx);
  ctx['packageUrlSetUp'] = (String url) => setUp(server, url);
}

/// Redirects [url] through [hops] redirects in all, the last one to
/// [target].
void _redirectHops(
  FakeReleaseServer server,
  String url,
  int hops,
  String target,
) {
  final chain = [url, for (var i = 2; i <= hops; i++) '$url-hop$i'];
  for (var i = 0; i < chain.length; i++) {
    server.redirect(chain[i], i + 1 < chain.length ? chain[i + 1] : target);
  }
}

void _registerPackageDownloadSteps(StepRegistry registry) {
  registry
    ..define(
      'the fake release server serves a valid package behind 2 HTTPS '
      'redirects',
      (ctx, args) => _onPackageUrl(ctx, (server, url) {
        server.servePackage(_assetUrl, _packageFixture);
        _redirectHops(server, url, 2, _assetUrl);
        ctx['packageRedirects'] = 2;
      }),
    )
    ..define(
      'the fake release server redirects the package URL to {string}',
      (ctx, args) => _onPackageUrl(ctx, (server, url) {
        final target = args[0]! as String;
        server
          ..redirect(url, target)
          // Served, so only the fetcher's rule keeps it from being fetched.
          ..servePackage(target, _packageFixture);
      }),
    )
    ..define(
      'the fake release server redirects the package URL 6 times',
      (ctx, args) => _onPackageUrl(ctx, (server, url) {
        server.servePackage(_assetUrl, _packageFixture);
        _redirectHops(server, url, 6, _assetUrl);
      }),
    )
    ..define(
      'the fake release server answers the package URL with a body beyond '
      'the package size limit',
      (ctx, args) => _onPackageUrl(ctx, (server, url) {
        server.serveEndless(url);
      }),
    )
    ..define('the user installs from the package URL {string}', (
      ctx,
      args,
    ) async {
      final url = args[0]! as String;
      final server = await releaseServer(ctx);
      final setUp = ctx['packageUrlSetUp'];
      if (setUp is void Function(String)) setUp(url);
      await _installFromUrl(ctx, server, url);
    })
    ..define('the host follows 2 redirects and downloads the package', (
      ctx,
      args,
    ) async {
      final server = await releaseServer(ctx);
      final hosts = [for (final r in server.requests) '${r.host}${r.path}'];
      final asset = Uri.parse(_assetUrl);
      if (hosts.length != 3 || hosts.last != '${asset.host}${asset.path}') {
        throw StateError('Expected 2 redirects, then the asset: $hosts');
      }
      if (!_stages(ctx).contains(InstallStage.validating)) {
        throw StateError('The package was not downloaded: ${_outcome(ctx)}');
      }
    })
    ..define('the host validates the downloaded package', (ctx, args) {
      final outcome = _outcome(ctx);
      if (!_stages(ctx).contains(InstallStage.validating) ||
          outcome is InstallRefused) {
        throw StateError('The package was not validated: $outcome');
      }
    })
    ..define('the consent screen is shown for the package', (ctx, args) {
      final requests = ctx['consentRequests'];
      if (requests is! List<ConsentRequest> || requests.length != 1) {
        throw StateError('No consent was asked: ${_outcome(ctx)}');
      }
      final request = requests.single;
      if (request.sourceKind != InstallSourceKind.url ||
          request.pluginId.isEmpty) {
        throw StateError('Unexpected consent request: $request');
      }
    })
    ..define('the install is refused with the message {string}', (ctx, args) {
      final expected = args[0]! as String;
      final outcome = _outcome(ctx);
      if (outcome is! InstallRefused || outcome.userMessage != expected) {
        throw StateError('Expected the refusal "$expected", got $outcome');
      }
    })
    ..define('the install is refused with a message that the link could not be '
        'followed', (ctx, args) {
      final outcome = _outcome(ctx);
      if (outcome is! InstallRefused ||
          !outcome.userMessage.contains('could not be followed')) {
        throw StateError('Expected a link refusal, got $outcome');
      }
    })
    ..define('no request is made to {string}', (ctx, args) async {
      final host = args[0]! as String;
      final server = await releaseServer(ctx);
      final looked = server.harness.resolver.lookups.where((h) => h == host);
      final asked = server.harness.requestsTo(host);
      if (looked.isNotEmpty || asked.isNotEmpty) {
        throw StateError('$host was contacted: $asked');
      }
    })
    ..define('the download is aborted before the package is validated', (
      ctx,
      args,
    ) {
      final outcome = _outcome(ctx);
      if (outcome is! PackageInvalid ||
          outcome.error.code != PackageErrorCode.packageTooLarge) {
        throw StateError('Expected package.too-large, got $outcome');
      }
      if (_stages(ctx).contains(InstallStage.validating)) {
        throw StateError('The package was validated');
      }
    });
}

InstallOutcome _outcome(ScenarioContext ctx) {
  final outcome = ctx['installOutcome'];
  if (outcome is! InstallOutcome) throw StateError('Nothing was installed');
  return outcome;
}

List<InstallStage> _stages(ScenarioContext ctx) {
  final stages = ctx['installStages'];
  return stages is List<InstallStage> ? stages : const [];
}

/// Installs [url] through the real installer and fetcher (see the library
/// comment), recording the outcome.
Future<void> _installFromUrl(
  ScenarioContext ctx,
  FakeReleaseServer server,
  String url,
) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final scratch = Directory.systemTemp.createTempSync('golpo_bdd_url_');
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
    UrlPackageSource(url, fetcher: server.fetcher()),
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
