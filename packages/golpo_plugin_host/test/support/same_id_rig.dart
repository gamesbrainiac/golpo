/// A rig for the same-id install tests and steps (task PLG-530): the real
/// installer, update path, trust store, bundled seeder and remover over an
/// in-memory database and a scratch root ([LinkUpdateRig]), with every
/// install source kind delivering a package built from the fixture generator
/// with TEST ONLY keys through the loopback fake release server, and a
/// byte-for-byte snapshot of everything an installed plugin owns.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'fake_release_server.dart';
import 'link_update_rig.dart';
import 'package_archive.dart' show sha256Hex;
import 'package_signer.dart';
import 'zip_builder.dart';

/// Every source a package can arrive from.
enum SameIdSource {
  file,
  url,
  repositoryPackage,
  repositoryManifest,
  manifestLink,
  manifestFile,
  bundled,
}

/// What a package looks like: its id, version and signer (unsigned when
/// null).
final class OfferedPackage {
  const OfferedPackage(
    this.signer, {
    required this.version,
    required this.id,
    this.network = const ['librivox.org'],
  });

  final TestSigningKey? signer;
  final String version;
  final String id;

  /// The network domains (archive sources only; unpacked sources always
  /// declare `librivox.org`).
  final List<String> network;
}

/// The result of delivering a package from one source.
final class Delivery {
  Delivery(this.outcome, this.consents);

  /// The installer's (or the bundled seeder's) outcome; null when the
  /// bundled seeder did not run the installer.
  final InstallOutcome? outcome;

  /// What was shown to the consent hook.
  final List<ConsentRequest> consents;
}

/// The rig. Call [close] at the end.
final class SameIdRig {
  SameIdRig._(this.link)
    : keychain = InMemorySecureKeyValueStore(),
      secrets = InMemorySecretRegistry() {
    secure = PluginSecureStorageService(store: keychain, secrets: secrets);
    storage = PluginStorageService(link.db);
  }

  static Future<SameIdRig> start() async =>
      SameIdRig._(await LinkUpdateRig.start());

  final LinkUpdateRig link;
  final InMemorySecureKeyValueStore keychain;
  final InMemorySecretRegistry secrets;
  late final PluginSecureStorageService secure;
  late final PluginStorageService storage;

  /// Bundled packages of the "app build" the next [launch] sees.
  final bundledCatalog = <BundledPluginPackage>[];

  LibraryDatabase get db => link.db;
  PluginUpdater get updater => link.updater;
  PluginInstaller get installer => link.updater.installer;
  TrustStore get trustStore => link.trustStore;
  FakeReleaseServer get server => link.server;

  TestSigningKey get publisher => link.publisher;
  TestSigningKey get other => link.other;
  TestSigningKey get firstParty => link.firstParty;

  Future<void> close() => link.close();

  /// The package bytes of [p] (network `librivox.org`, secure storage).
  Future<Uint8List> archive(OfferedPackage p) =>
      link.package(p.signer, version: p.version, id: p.id, network: p.network);

  /// Installs [p] from a file, accepting the consent; returns the record.
  Future<InstalledPlugin> installByFile(OfferedPackage p) async {
    final outcome = await installer.install(
      PackageBytesSource(await archive(p), name: '${p.id}.golpo'),
      consent: (_) async => ConsentDecision.accept,
    );
    if (outcome is! Installed) throw StateError('Not installed: $outcome');
    return outcome.plugin;
  }

  /// Writes key-value storage, secure storage (the sign-in token) and a
  /// settings-like row for [id].
  Future<void> seedData(String id) async {
    await storage.set(id, 'history', 'value-of-$id');
    await secure.set(id, 'token', 'secret-token-of-$id');
  }

  /// Everything [id] owns, as one comparable string: the install row, the
  /// pin, every file under `plugins/<id>/` with its bytes' hash, the
  /// key-value rows and the secure storage items of the id.
  Future<String> snapshot(String id) async {
    final record = await installer.installed.byId(id);
    final pin = await trustStore.pinFor(id);
    final rows = await db
        .customSelect(
          'SELECT * FROM plugin_installs WHERE plugin_id = ?',
          variables: [Variable<String>(id)],
        )
        .get();
    final kv = await db
        .customSelect(
          'SELECT * FROM plugin_kv WHERE plugin_id = ? ORDER BY key',
          variables: [Variable<String>(id)],
        )
        .get();
    final pins = await db
        .customSelect(
          'SELECT * FROM plugin_key_pins WHERE plugin_id = ?',
          variables: [Variable<String>(id)],
        )
        .get();
    final files = <String>[];
    final dir = installer.layout.pluginDir(id);
    if (dir.existsSync()) {
      final entries = dir.listSync(recursive: true, followLinks: false)
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final e in entries) {
        final rel = e.path.substring(dir.path.length);
        files.add(
          e is File ? '$rel ${sha256Hex(e.readAsBytesSync())}' : '$rel/',
        );
      }
    }
    final items =
        keychain.items.entries
            .where((e) => e.key.contains('.$id.') || e.key.endsWith('.$id'))
            .map((e) => '${e.key}=${e.value}')
            .toList()
          ..sort();
    return [
      'record ${record?.version} ${record?.signerKeyId} '
          '${record?.manifestSha256} ${record?.bundleSha256} ${record?.trust}',
      'pin ${pin?.key?.keyId} ${pin?.isUnsigned} ${pin?.sequence}',
      for (final r in rows) 'row ${r.data}',
      for (final r in pins) 'pinRow ${r.data}',
      for (final r in kv) 'kv ${r.data}',
      ...files,
      ...items,
    ].join('\n');
  }

  /// Delivers [p] from [source] the way the user (or, for [SameIdSource
  /// .bundled], an app launch after an app update) does. [consent] answers
  /// every consent request after it is recorded; [bundledEntryId] and
  /// [bundledEntryVersion] list the bundled package under another id or
  /// version than its manifest's.
  Future<Delivery> deliver(
    SameIdSource source,
    OfferedPackage p, {
    ConsentDecision consent = ConsentDecision.accept,
    String? bundledEntryId,
    String? bundledEntryVersion,
    InstallCancellation? cancellation,
    Future<void> Function()? whileAsked,
  }) async {
    final consents = <ConsentRequest>[];
    Future<ConsentDecision> hook(ConsentRequest r) async {
      consents.add(r);
      if (whileAsked != null) await whileAsked();
      return consent;
    }

    if (source == SameIdSource.bundled) {
      final bytes = await archive(p);
      final entryId = bundledEntryId ?? p.id;
      bundledCatalog
        ..removeWhere((e) => e.id == entryId)
        ..add(
          BundledPluginPackage(
            id: entryId,
            version: bundledEntryVersion ?? p.version,
            open: () => Stream.value(bytes),
          ),
        );
      final report = await launch(updateConsent: hook);
      var result = report.of(entryId);
      if (result?.status == BundledSeedStatus.offered) {
        // A plugin that only the user installs: they tap Install.
        result = await _seeder(hook).installOffered(entryId, consent: hook);
      }
      return Delivery(result?.outcome, consents);
    }
    final outcome = await installer.install(
      await sourceFor(source, p),
      consent: hook,
      cancellation: cancellation,
    );
    return Delivery(outcome, consents);
  }

  /// An app launch: a new bundled seeder over [bundledCatalog].
  Future<BundledSeedReport> launch({ConsentHook? updateConsent}) =>
      _seeder(updateConsent).seedOnFirstLaunch();

  BundledPluginSeeder _seeder(ConsentHook? updateConsent) =>
      updateConsent == null
      ? BundledPluginSeeder(
          installer: installer,
          catalog: _Catalog(bundledCatalog),
          store: BundledSeedStore(db),
        )
      : BundledPluginSeeder(
          installer: installer,
          catalog: _Catalog(bundledCatalog),
          store: BundledSeedStore(db),
          updateConsent: updateConsent,
        );

  var _serial = 0;

  /// A fresh install source of kind [source] for [p] (not bundled), served
  /// at addresses no earlier delivery used.
  Future<InstallSource> sourceFor(SameIdSource source, OfferedPackage p) async {
    final n = _serial++;
    final fetcher = server.fetcher();
    switch (source) {
      case SameIdSource.file:
        return PackageBytesSource(await archive(p), name: '${p.id}.golpo');
      case SameIdSource.url:
        final url = 'https://$fakeAssetHost/links/$n/latest.golpo';
        server.serve(url, await archive(p));
        return UrlPackageSource(url, fetcher: fetcher);
      case SameIdSource.repositoryPackage:
        final address = 'https://github.com/acme/golpo-$n';
        link.serveRelease(address, p.version, await archive(p));
        final release = await server.resolver().latestRelease(
          RepositoryAddress.tryParse(address)!,
        );
        return release.source(release.onlyAsset!, fetcher);
      case SameIdSource.repositoryManifest:
        const owner = 'acme';
        final repo = 'manifest-$n';
        final tag = 'v${p.version}';
        server.serveLatestRelease(
          owner,
          repo,
          tag: tag,
          assets: [
            'manifest.json',
            'plugin.js',
            if (p.signer != null) 'signature',
          ],
        );
        await link.serveManifestFiles(
          'https://$fakeAssetHost/$owner/$repo/$tag/manifest.json',
          version: p.version,
          signer: p.signer,
          id: p.id,
        );
        final release = await server.resolver().latestRelease(
          RepositoryAddress.tryParse('https://github.com/$owner/$repo')!,
        );
        return release.source(release.onlyAsset!, fetcher);
      case SameIdSource.manifestLink:
        final url = 'https://$fakeAssetHost/manifests/$n/manifest.json';
        await link.serveManifestFiles(
          url,
          version: p.version,
          signer: p.signer,
          id: p.id,
        );
        return ManifestLinkSource(url, fetcher: fetcher);
      case SameIdSource.manifestFile:
        final entries = await _unpackedEntries(p);
        List<int>? named(String name) {
          for (final e in entries) {
            if (e.name == name) return e.data;
          }
          return null;
        }

        final bundle = entries.firstWhere(
          (e) => e.name != 'manifest.json' && e.name != 'signature',
        );
        return ManifestFileSource.bytes(
          manifest: named('manifest.json')!,
          bundle: bundle.data,
          signature: named('signature'),
          manifestName: 'manifest.json',
        );
      case SameIdSource.bundled:
        throw ArgumentError('bundled packages are delivered by a launch');
    }
  }

  /// The unpacked files of [p], as [LinkUpdateRig.serveManifestFiles]
  /// serves them.
  Future<List<ZipEntry>> _unpackedEntries(OfferedPackage p) =>
      signedPackageEntries(
        p.signer,
        withIcon: false,
        bundle: utf8.encode(
          'function search() { return ["${p.version}"]; }\n'
          'function getDetails() { return null; }\n',
        ),
        overrides: {
          'id': p.id,
          'version': p.version,
          'capabilities': ['search'],
          'permissions': {
            'network': ['librivox.org'],
            'secureStorage': true,
          },
        },
      );
}

final class _Catalog implements BundledPluginCatalog {
  _Catalog(this._packages);
  final List<BundledPluginPackage> _packages;

  @override
  Future<List<BundledPluginPackage>> packages() async => [..._packages];

  @override
  Future<Set<String>> reservedIds() async => {for (final p in _packages) p.id};
}
