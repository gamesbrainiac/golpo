/// A rig for the link-update tests and steps (task PLG-518): the real update
/// path, the real [LinkUpdateChecker], an in-memory database and a scratch
/// root, wired to the loopback fake release server, a fake clock and a fake
/// connectivity. Packages are built from the fixture generator with TEST
/// ONLY keys.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel, unknownLabel;

import 'fake_release_server.dart';
import 'package_signer.dart';
import 'zip_builder.dart';

/// The plugin id every rig package carries.
const linkPluginId = 'org.librivox.catalog';

/// The repository the scenarios use.
const linkRepositoryAddress = 'https://github.com/acme/store-plugin';

/// A clock the test moves by hand.
final class FakeClock {
  FakeClock([DateTime? start]) : now = start ?? DateTime.utc(2026, 12, 18, 9);

  DateTime now;

  DateTime call() => now;

  void advance(Duration by) => now = now.add(by);
}

/// Connectivity the test sets by hand.
final class FakeNetwork implements UpdateNetwork {
  bool wifi = true;

  /// How often the checker asked.
  int asked = 0;

  @override
  Future<bool> isOnWifi() async {
    asked++;
    return wifi;
  }
}

/// A migration context over the library database.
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

/// What a consent hook was shown.
final class RecordedConsent {
  final requests = <ConsentRequest>[];

  /// Declines every request after recording it.
  Future<ConsentDecision> decline(ConsentRequest request) async {
    requests.add(request);
    return ConsentDecision.decline;
  }

  /// Accepts every request after recording it.
  Future<ConsentDecision> accept(ConsentRequest request) async {
    requests.add(request);
    return ConsentDecision.accept;
  }
}

final class LinkUpdateRig {
  LinkUpdateRig._({
    required this.server,
    required this.db,
    required this.scratch,
    required this.clock,
    required this.network,
    required this.publisher,
    required this.other,
    required this.firstParty,
    required this.trustStore,
  }) {
    updater = PluginUpdater(
      db: db,
      trustStore: trustStore,
      root: scratch,
      storeSafe: false,
      clock: clock.call,
      reservedIds: () => reservedIds(),
    );
    checker = _checker();
  }

  /// Starts the rig; call [close] at the end.
  static Future<LinkUpdateRig> start() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final server = await FakeReleaseServer.start();
    final scratch = Directory.systemTemp.createTempSync('golpo_link_update_');
    final db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Migration(db));
    }
    final firstParty = await TestSigningKey.fromLabel(firstPartyLabel);
    final clock = FakeClock();
    return LinkUpdateRig._(
      server: server,
      db: db,
      scratch: scratch,
      clock: clock,
      network: FakeNetwork(),
      publisher: await TestSigningKey.fromLabel(pinnedLabel),
      other: await TestSigningKey.fromLabel(unknownLabel),
      firstParty: firstParty,
      trustStore: TrustStore(
        db,
        firstParty: FirstPartyKeys.of([firstParty.key], productBuild: false),
        clock: clock.call,
      ),
    );
  }

  final FakeReleaseServer server;
  final LibraryDatabase db;
  final Directory scratch;
  final FakeClock clock;
  final FakeNetwork network;

  /// The TEST ONLY key the signed plugin is published with.
  final TestSigningKey publisher;

  /// A TEST ONLY key that is not the publisher's.
  final TestSigningKey other;
  final TestSigningKey firstParty;
  final TrustStore trustStore;
  late final PluginUpdater updater;

  /// The ids only the first-party key may publish; default: none.
  ReservedPluginIds reservedIds = () async => const {};
  late LinkUpdateChecker checker;

  /// The global "Check for updates" switch the checker reads.
  bool checksEnabled = true;

  LinkUpdateChecker _checker() => LinkUpdateChecker(
    updater: updater,
    db: db,
    fetcher: server.fetcher(),
    resolver: server.resolver(),
    network: network,
    clock: clock.call,
    checksEnabled: () => checksEnabled,
  );

  /// A new checker over the same database, as after an app restart.
  LinkUpdateChecker restart() => checker = _checker();

  InstalledPluginStore get installed => updater.installer.installed;

  Future<void> close() async {
    await server.close();
    await db.close();
    if (scratch.existsSync()) scratch.deleteSync(recursive: true);
  }

  /// A package of [id] (default [linkPluginId]) at [version] signed by
  /// [signer] (unsigned when null).
  Future<Uint8List> package(
    TestSigningKey? signer, {
    String version = '1.2.0',
    List<String> network = const ['librivox.org'],
    String id = linkPluginId,
  }) async => buildZip(
    await signedPackageEntries(
      signer,
      bundle: utf8.encode(
        'function search() { return ["$version"]; }\n'
        'function getDetails() { return null; }\n',
      ),
      overrides: {
        'id': id,
        'version': version,
        // `*` needs plugin API 1.3.
        if (network.contains('*')) 'apiVersion': '1.3',
        'capabilities': ['search'],
        'permissions': {'network': network, 'secureStorage': true},
      },
    ),
  );

  /// Makes the repository's latest release carry [bytes] as `store.golpo`,
  /// tagged `v<version>`. With [etag] the release document and the package
  /// answer conditional requests.
  void serveRelease(
    String address,
    String version,
    List<int> bytes, {
    String? etag,
  }) {
    final parsed = RepositoryAddress.tryParse(address)!;
    final tag = 'v$version';
    server.serveLatestRelease(
      parsed.owner,
      parsed.repo,
      tag: tag,
      assets: const ['store.golpo'],
      etag: etag,
    );
    server.serve(
      'https://$fakeAssetHost/${parsed.owner}/${parsed.repo}/$tag/store.golpo',
      bytes,
    );
  }

  /// Installs the plugin from the repository at [version], the way the user
  /// does (the resolver, the package fetcher, the installer), and returns
  /// its record.
  Future<InstalledPlugin> installFromRepository(
    String address, {
    String version = '1.2.0',
    TestSigningKey? signer,
    String? etag,
  }) async {
    serveRelease(
      address,
      version,
      await package(signer, version: version),
      etag: etag,
    );
    final release = await server.resolver().latestRelease(
      RepositoryAddress.tryParse(address)!,
    );
    final outcome = await updater.installer.install(
      release.source(release.onlyAsset!, server.fetcher()),
      consent: (_) async => ConsentDecision.accept,
    );
    if (outcome is! Installed) throw StateError('Not installed: $outcome');
    return outcome.plugin;
  }

  /// Installs the plugin from a package link at [version].
  Future<InstalledPlugin> installFromLink(
    String url, {
    String version = '1.2.0',
    TestSigningKey? signer,
    String? etag,
    String? lastModified,
  }) async {
    server.serveConditional(
      url,
      await package(signer, version: version),
      etag: etag,
      lastModified: lastModified,
    );
    final outcome = await updater.installer.install(
      UrlPackageSource(url, fetcher: server.fetcher()),
      consent: (_) async => ConsentDecision.accept,
    );
    if (outcome is! Installed) throw StateError('Not installed: $outcome');
    return outcome.plugin;
  }

  /// Serves the files of the plugin at [version] (manifest, bundle and,
  /// when [signer] is given, `signature`) beside [manifestUrl]; without a
  /// signer a `signature` left from an earlier call is removed (404 means
  /// unsigned).
  Future<void> serveManifestFiles(
    String manifestUrl, {
    String version = '1.2.0',
    TestSigningKey? signer,
    String id = linkPluginId,
  }) async {
    final directory = manifestUrl.substring(
      0,
      manifestUrl.lastIndexOf('/') + 1,
    );
    server.harness.routes.remove(
      '$fakeAssetHost${Uri.parse('${directory}signature').path}',
    );
    final entries = await signedPackageEntries(
      signer,
      withIcon: false,
      bundle: utf8.encode(
        'function search() { return ["$version"]; }\n'
        'function getDetails() { return null; }\n',
      ),
      overrides: {
        'id': id,
        'version': version,
        'capabilities': ['search'],
        'permissions': {
          'network': ['librivox.org'],
          'secureStorage': true,
        },
      },
    );
    for (final entry in entries) {
      server.serve('$directory${entry.name}', entry.data);
    }
  }

  /// Installs the plugin from a manifest link at [version].
  Future<InstalledPlugin> installFromManifestLink(
    String url, {
    String version = '1.2.0',
    TestSigningKey? signer,
  }) async {
    await serveManifestFiles(url, version: version, signer: signer);
    final outcome = await updater.installer.install(
      ManifestLinkSource(url, fetcher: server.fetcher()),
      consent: (_) async => ConsentDecision.accept,
    );
    if (outcome is! Installed) throw StateError('Not installed: $outcome');
    return outcome.plugin;
  }

  /// Makes the repository's latest release `v<version>` carry `manifest.json`
  /// and the bundle (and `signature` when [signer] is given), no `.golpo`
  /// asset.
  Future<void> serveManifestRelease(
    String address,
    String version, {
    TestSigningKey? signer,
  }) async {
    final parsed = RepositoryAddress.tryParse(address)!;
    final tag = 'v$version';
    server.serveLatestRelease(
      parsed.owner,
      parsed.repo,
      tag: tag,
      assets: ['manifest.json', 'plugin.js', if (signer != null) 'signature'],
    );
    await serveManifestFiles(
      'https://$fakeAssetHost/${parsed.owner}/${parsed.repo}/$tag/manifest.json',
      version: version,
      signer: signer,
    );
  }

  /// Installs the plugin from the repository's manifest release at
  /// [version] the way the user does.
  Future<InstalledPlugin> installFromManifestRelease(
    String address, {
    String version = '1.2.0',
    TestSigningKey? signer,
  }) async {
    await serveManifestRelease(address, version, signer: signer);
    final release = await server.resolver().latestRelease(
      RepositoryAddress.tryParse(address)!,
    );
    final outcome = await updater.installer.install(
      release.source(release.onlyAsset!, server.fetcher()),
      consent: (_) async => ConsentDecision.accept,
    );
    if (outcome is! Installed) throw StateError('Not installed: $outcome');
    return outcome.plugin;
  }

  /// The stored record of [linkPluginId].
  Future<InstalledPlugin> current() async =>
      (await installed.byId(linkPluginId))!;
}
