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
/// The repository steps are real (task PLG-516): the fake server serves a
/// GitHub-style latest release, the real [RepositoryResolver] looks it up,
/// and one asset goes through the real installer with a
/// [RepositoryPackageSource]. A lookup that gives no package is recorded as
/// a [RepositoryLookupRefused] outcome; several assets are recorded as
/// `repoRelease` and nothing is downloaded.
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
  'a plugin installed from the repository {string} at version {string}',
  'a signed plugin installed from the repository {string} at version {string}',
  'an unsigned plugin installed from the repository {string} at version {string}',
  "no request is made to the plugin's update source",
  "the fake release server's latest release is signed by a different publisher key without a valid rotation statement",
  "the fake release server's latest release of that repository adds the network domain {string}",
  "the fake release server's latest release of that repository contains version {string}",
  'the full consent request is shown again with the warning {string}',
  'the host checks that plugin for updates',
  'the host runs its update checks',
  'the installed version is still {string}',
  'the plugin is reported as having an update available',
  'the risk tick is required',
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
  _registerRepositorySteps(registry);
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
) => _installFrom(ctx, UrlPackageSource(url, fetcher: server.fetcher()));

/// Installs [source] through the real installer, recording the outcome.
Future<void> _installFrom(ScenarioContext ctx, InstallSource source) async {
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

/// The owner and repository of a `https://github.com/<owner>/<repo>` text.
RepositoryAddress _address(String text) {
  final address = RepositoryAddress.tryParse(text);
  if (address == null) throw StateError('Not a repository address: $text');
  return address;
}

/// Serves the latest release [tag] of [text] with one asset per name, and
/// the fixture package at each asset link.
Future<void> _serveRelease(
  ScenarioContext ctx,
  String text,
  String tag,
  List<String> names,
) async {
  final server = await releaseServer(ctx);
  final address = _address(text);
  ctx['repositoryAddress'] = text;
  server.serveLatestRelease(
    address.owner,
    address.repo,
    tag: tag,
    assets: names,
  );
  for (final name in names) {
    server.servePackage(
      'https://$fakeAssetHost/${address.owner}/${address.repo}/$tag/$name',
      _packageFixture,
    );
  }
}

/// Looks up the repository and installs its only asset; several assets are
/// recorded for the user to choose from; no package is a refusal.
Future<void> _installFromRepository(ScenarioContext ctx, String text) async {
  final server = await releaseServer(ctx);
  ctx
    ..['leftovers'] = <String>[]
    ..['staged'] = null;
  try {
    final release = await server.resolver().latestRelease(_address(text));
    ctx['repoRelease'] = release;
    final asset = release.onlyAsset;
    if (asset == null) return;
    await _installFrom(ctx, release.source(asset, server.fetcher()));
  } on RepositoryLookupException catch (e) {
    ctx['installOutcome'] = RepositoryLookupRefused(e.failure);
  }
}

RepositoryRelease _release(ScenarioContext ctx) {
  final release = ctx['repoRelease'];
  if (release is! RepositoryRelease) {
    throw StateError('No release was found: ${_outcome(ctx)}');
  }
  return release;
}

void _registerRepositorySteps(StepRegistry registry) {
  registry
    ..define(
      'the fake release server has the repository {string} whose latest '
      'release {string} has one {string} asset',
      (ctx, args) => _serveRelease(
        ctx,
        args[0]! as String,
        args[1]! as String,
        ['store${args[2]}'],
      ),
    )
    ..define(
      'the fake release server has the repository {string} whose latest '
      'release {string} has the {string} assets {string} and {string}',
      (ctx, args) => _serveRelease(
        ctx,
        args[0]! as String,
        args[1]! as String,
        [args[3]! as String, args[4]! as String],
      ),
    )
    ..define('the fake release server has the repository {string} with no '
        'release', (ctx, args) async {
      final address = _address(args[0]! as String);
      (await releaseServer(ctx)).failApi(address.owner, address.repo, 404);
    })
    ..define('the fake release server limits requests to the repository '
        '{string}', (ctx, args) async {
      final address = _address(args[0]! as String);
      (await releaseServer(ctx)).failApi(address.owner, address.repo, 429);
    })
    ..define(
      'the fake release server answers {string} with a web page',
      (ctx, args) async =>
          (await releaseServer(ctx)).serveWebPage(args[0]! as String),
    )
    ..define(
      'the user installs from the repository address {string}',
      (ctx, args) => _installFromRepository(ctx, args[0]! as String),
    )
    ..define('the user installs from the link {string}', (ctx, args) async {
      final text = args[0]! as String;
      if (RepositoryAddress.tryParse(text) != null) {
        return _installFromRepository(ctx, text);
      }
      final server = await releaseServer(ctx);
      await _installFromUrl(ctx, server, text);
    })
    ..define('the host downloads and validates that asset', (ctx, args) {
      final release = _release(ctx);
      final outcome = _outcome(ctx);
      final asked = ctx['consentRequests'];
      if (release.assets.length != 1 ||
          !_stages(ctx).contains(InstallStage.validating) ||
          outcome is InstallRefused ||
          asked is! List<ConsentRequest> ||
          asked.length != 1) {
        throw StateError('The asset was not installed: $outcome');
      }
    })
    ..define('the consent screen names the repository {string} and the '
        'release version {string}', (ctx, args) {
      final request = (ctx['consentRequests']! as List<ConsentRequest>).single;
      final release = _release(ctx);
      if (request.sourceKind != InstallSourceKind.repo ||
          !request.sourceOrigin.endsWith('/${args[0]}') ||
          release.address.name != args[0] ||
          release.version != args[1]) {
        throw StateError(
          'Consent names ${request.sourceOrigin} ${release.version}',
        );
      }
    })
    ..define('the host lists the packages {string} and {string} by file '
        'name', (ctx, args) {
      final names = [for (final a in _release(ctx).assets) a.name];
      if (names.join(',') != '${args[0]},${args[1]}') {
        throw StateError('Listed $names');
      }
    })
    ..define('nothing is downloaded until the user chooses one', (
      ctx,
      args,
    ) async {
      final server = await releaseServer(ctx);
      final hosts = {for (final r in server.requests) r.host};
      if (hosts.contains(fakeAssetHost) || ctx['installOutcome'] != null) {
        throw StateError('A package was downloaded: $hosts');
      }
    })
    ..define('the host says the repository could not be checked right now', (
      ctx,
      args,
    ) {
      final outcome = _outcome(ctx);
      if (outcome is! RepositoryLookupRefused ||
          outcome.failure != RepositoryLookupFailure.unavailable ||
          !outcome.userMessage.contains('could not be checked right now')) {
        throw StateError('Expected an unavailable lookup, got $outcome');
      }
    })
    ..define('Retry is offered', (ctx, args) {
      final outcome = _outcome(ctx);
      if (outcome is! RepositoryLookupRefused || !outcome.canRetry) {
        throw StateError('No Retry for $outcome');
      }
    })
    ..define(
      'a package reached from the repository address {string}',
      (ctx, args) =>
          _serveRelease(ctx, args[0]! as String, 'v1.0.0', ['store.golpo']),
    )
    ..define('the consent request is built for the install', (ctx, args) async {
      final address = _address(ctx['repositoryAddress']! as String);
      await _installFromRepository(ctx, address.url);
    })
    ..define('it states that Golpo will contact {string} to look for updates', (
      ctx,
      args,
    ) {
      final asked = ctx['consentRequests'];
      if (asked is! List<ConsentRequest> || asked.length != 1) {
        throw StateError('No consent was asked: ${_outcome(ctx)}');
      }
      final request = asked.single;
      if (!request.disclosesUpdateChecks ||
          request.sourceKind != InstallSourceKind.repo ||
          request.sourceOrigin != args[0]) {
        throw StateError('No update check disclosed: $request');
      }
    })
    ..define('the host explains which kinds of link it accepts', (ctx, args) {
      final message = linkKindsExplanation(_outcome(ctx));
      if (message == null || !message.contains('GitHub repository')) {
        throw StateError('No explanation for ${_outcome(ctx)}');
      }
    });
}
