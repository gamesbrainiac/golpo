// First-launch seeding of the shipped bundled plugins (REF-209, task 2.9 of
// add-reference-plugins): the real `app/assets/plugins/` index and packages,
// written by tools/bundle-plugins.sh, go through the real installer under the
// shipped first-party key, exactly as the app's asset catalog hands them over.
// The key is the TEST ONLY placeholder (docs/first-party-key.md).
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

/// The catalog the app builds over its assets, over the asset folder.
final class _FolderCatalog implements BundledPluginCatalog {
  _FolderCatalog(this.dir, this.index);
  final Directory dir;
  final BundledPluginIndex index;

  @override
  Future<List<BundledPluginPackage>> packages() async => [
    for (final e in index.entries)
      BundledPluginPackage(
        id: e.id,
        version: e.version,
        open: () => Stream.value(
          Uint8List.fromList(File('${dir.path}/${e.file}').readAsBytesSync()),
        ),
      ),
  ];
}

void main() {
  late Directory assets;
  late Directory trust;
  late Directory tmp;
  late LibraryDatabase db;
  late BundledPluginIndex index;
  final now = DateTime.utc(2026, 12, 10, 9);

  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    assets = [
      Directory('../../app/assets/plugins'),
      Directory('app/assets/plugins'),
    ].firstWhere((d) => File('${d.path}/index.json').existsSync());
    trust = Directory(
      '${assets.path}/../../../packages/golpo_plugin_host/'
      'assets/trust',
    );
    index = BundledPluginIndex.parse(
      File('${assets.path}/index.json').readAsBytesSync(),
    );
  });

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('golpo-seeding-');
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
  });

  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  BundledPluginSeeder seeder() {
    final keys = FirstPartyKeys.parse(
      File('${trust.path}/first_party_keys.json').readAsBytesSync(),
    );
    return BundledPluginSeeder(
      installer: PluginInstaller(
        db: db,
        trustStore: TrustStore(db, firstParty: keys, clock: () => now),
        root: Directory('${tmp.path}/root')..createSync(),
        storeSafe: true,
        clock: () => now,
      ),
      catalog: _FolderCatalog(assets, index),
      store: BundledSeedStore(db, clock: () => now),
    );
  }

  test('the index lists LibriVox and no fixture plugin', () {
    expect(index.entries.map((e) => e.id), ['org.golpo.librivox']);
    // Signed with the public TEST ONLY key: a product build must not list it.
    expect(index.entries.single.placeholder, isTrue);
  });

  test('first launch installs LibriVox as an enabled first-party plugin, '
      'from the bundle, with intact files', () async {
    final report = await seeder().seedOnFirstLaunch();
    expect(report.problems, isEmpty);
    expect(report.results.map((r) => (r.pluginId, r.status)), [
      ('org.golpo.librivox', BundledSeedStatus.installed),
    ]);

    final store = InstalledPluginStore(db);
    final librivox = (await store.byId('org.golpo.librivox'))!;
    expect(librivox.trust, TrustLevel.firstParty);
    expect(librivox.sourceKind, InstallSourceKind.bundled);
    expect(librivox.enabled, isTrue);
    expect(
      await store.checkFiles(
        librivox,
        InstallLayout(Directory('${tmp.path}/root')),
      ),
      isA<InstalledFilesIntact>(),
    );
    expect((await store.all()).map((p) => p.pluginId), ['org.golpo.librivox']);
  });

  test('a removed LibriVox is restored from the bundle and enabled', () async {
    final s = seeder();
    await s.seedOnFirstLaunch();
    await db.customStatement(
      'DELETE FROM plugin_installs WHERE plugin_id = ?',
      ['org.golpo.librivox'],
    );
    expect(
      (await s.seedOnFirstLaunch()).results.single.status,
      BundledSeedStatus.removedByUser,
    );

    final restored = await s.restoreBuiltIns();
    expect(restored.problems, isEmpty);
    expect(restored.results.single.status, BundledSeedStatus.installed);
    final row = (await InstalledPluginStore(db).byId('org.golpo.librivox'))!;
    expect(row.enabled, isTrue);
    expect(row.trust, TrustLevel.firstParty);
  });
}
