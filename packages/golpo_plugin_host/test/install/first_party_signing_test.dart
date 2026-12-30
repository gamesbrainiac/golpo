// The whole chain of the owner's plugin key (REF-211, task 2.11 of
// add-reference-plugins): in a throwaway copy of the repository the real
// commands make a THROWAWAY key, put its public half into the app's key file,
// sign the revocation list and the three first-party plugins, and bundle them
// for a release (tools/release/test/first-party-fixture.mjs). The rules of a
// RELEASE build then have to accept the result: the key file, the list and the
// plugins, installed by the real installer as the app does on first launch.
@Timeout(Duration(seconds: 120))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

final class _Ctx implements MigrationContext {
  _Ctx(this.db);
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

/// The bundled plugins as a release build lists them (what the app's
/// `AssetBundledPluginCatalog` does).
final class _ReleaseCatalog implements BundledPluginCatalog {
  _ReleaseCatalog(this.dir, this.index);
  final Directory dir;
  final BundledPluginIndex index;

  @override
  Future<Set<String>> reservedIds() async => index.ids;

  @override
  Future<List<BundledPluginPackage>> packages() async => [
    for (final e in index.offeredEntries(productBuild: true, openEdition: true))
      BundledPluginPackage(
        id: e.id,
        version: e.version,
        name: e.name,
        description: e.description,
        open: () => Stream.value(
          Uint8List.fromList(File('${dir.path}/${e.file}').readAsBytesSync()),
        ),
      ),
  ];
}

void main() {
  const ids = ['org.golpo.librivox', 'org.golpo.openlibrary'];
  // Offered, and installed when the user asks.
  const audnexus = 'org.golpo.audnexus';
  final repo = Directory('tools/release').existsSync() ? '.' : '../..';
  late Directory tmp;
  late String copy;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('golpo-first-party-signing-');
    final base = Directory('${tmp.path}/fixture')..createSync();
    final r = await Process.run('node', [
      'tools/release/test/first-party-fixture.mjs',
      base.absolute.path,
    ], workingDirectory: repo);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    copy = '${base.path}/repo';
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  FirstPartyKeys keysOf(String root) => FirstPartyKeys.parse(
    File('$root/packages/golpo_plugin_host/$firstPartyKeysAssetPath')
        .readAsBytesSync(),
    productBuild: true,
  );

  /// First launch with [keys] over the bundle of the copy, and Install tapped
  /// on Audnexus.
  Future<(BundledSeedReport, InstalledPluginStore)> firstLaunch(
    FirstPartyKeys keys,
  ) async {
    final now = DateTime.utc(2026, 12, 27, 9);
    final db = LibraryDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    final assets = Directory('$copy/app/release_plugins');
    final catalog = _ReleaseCatalog(
      assets,
      BundledPluginIndex.parse(
        File('${assets.path}/index.json').readAsBytesSync(),
      ),
    );
    final seeder = BundledPluginSeeder(
      installer: PluginInstaller(
        db: db,
        trustStore: TrustStore(db, firstParty: keys, clock: () => now),
        root: tmp.createTempSync('root-'),
        // As PluginHost does: these ids are only for Golpo's own key.
        reservedIds: catalog.reservedIds,
        clock: () => now,
      ),
      catalog: catalog,
      store: BundledSeedStore(db, clock: () => now),
    );
    final report = await seeder.seedOnFirstLaunch();
    await seeder.installOffered(
      audnexus,
      consent: (_) async => ConsentDecision.accept,
    );
    return (report, InstalledPluginStore(db));
  }

  test('a release build with the key installs the signed plugins as '
      'first-party', () async {
    final keys = keysOf(copy);
    expect(keys.isDevelopmentPlaceholder, isFalse);
    final (report, store) = await firstLaunch(keys);
    expect(report.problems, isEmpty);
    expect(report.results.map((r) => (r.pluginId, r.status)), [
      for (final id in ids) (id, BundledSeedStatus.installed),
      (audnexus, BundledSeedStatus.offered),
    ]);
    for (final id in [...ids, audnexus]) {
      final plugin = (await store.byId(id))!;
      expect(plugin.trust, TrustLevel.firstParty, reason: id);
      expect(plugin.enabled, isTrue, reason: id);
    }
  });

  test('a build that holds another key installs none of them', () async {
    final other = PublisherKey.fromKeyId(
      // RFC 8032, test vector 1: a public key nobody uses.
      'ed25519:11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo',
    )!;
    final (report, store) = await firstLaunch(FirstPartyKeys.of([other]));
    expect(report.problems, hasLength(ids.length));
    expect(await store.all(), isEmpty);
  });

  test('the revocation list verifies under the key', () async {
    final list = RevocationList.parse(
      File('$copy/packages/golpo_plugin_host/assets/trust/revoked.json')
          .readAsBytesSync(),
    );
    expect(await list.verify(keysOf(copy)), isNull);
  });
}
