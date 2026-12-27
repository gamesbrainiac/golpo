// First-launch seeding of the shipped bundled plugins (REF-209, task 2.9 of
// add-reference-plugins): the real `app/assets/plugins/` index and packages,
// written by tools/bundle-plugins.sh, go through the real installer under the
// shipped first-party key, exactly as the app's asset catalog hands them over.
// The same for the TEST ONLY key and for the owner's (docs/first-party-key.md).
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/test_only_app.dart' show signerOf;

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
  Future<Set<String>> reservedIds() async => index.ids;

  @override
  Future<List<BundledPluginPackage>> packages() async => [
    for (final e in index.entries)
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

  const ids = [
    'org.golpo.librivox',
    'org.golpo.openlibrary',
    'org.golpo.gutenberg',
  ];

  test('the index lists the three first-party plugins and no fixture '
      'plugin', () {
    expect(index.entries.map((e) => e.id), ids);
  });

  test('a product build is offered exactly the plugins that a finished app may '
      'have', () async {
    // Marked as placeholder, so left out of a product build: every package
    // that a public TEST ONLY key signed, and Project Gutenberg while its
    // contact address is one (tools/guardrails/gutenberg-contact.sh).
    final guard =
        '${assets.path}/../../../tools/guardrails/'
        'gutenberg-contact.sh';
    final contact = await Process.run('sh', [guard]);
    expect(contact.exitCode, 0, reason: '${contact.stderr}');
    final contactIsPlaceholder =
        (contact.stdout as String).trim() == 'placeholder';

    final packages = await _FolderCatalog(assets, index).packages();
    for (final (i, entry) in index.entries.indexed) {
      final signedInPublic = testOnlyKeyIds.contains(
        await signerOf(packages[i]),
      );
      expect(
        entry.placeholder,
        signedInPublic ||
            (entry.id == 'org.golpo.gutenberg' && contactIsPlaceholder),
        reason: entry.id,
      );
    }
  });

  test(
    'the index names and describes each plugin as its manifest does',
    () async {
      await seeder().seedOnFirstLaunch();
      final store = InstalledPluginStore(db);
      for (final package in await _FolderCatalog(assets, index).packages()) {
        final manifest = (await store.byId(package.id))!.manifest;
        expect(package.name, manifest.name);
        expect(package.description, manifest.description);
      }
    },
  );

  test(
    'first launch installs all three plugins as enabled first-party plugins, '
    'from the bundle, with intact files',
    () async {
      final report = await seeder().seedOnFirstLaunch();
      expect(report.problems, isEmpty);
      expect(report.results.map((r) => (r.pluginId, r.status)), [
        for (final id in ids) (id, BundledSeedStatus.installed),
      ]);

      final store = InstalledPluginStore(db);
      for (final id in ids) {
        final plugin = (await store.byId(id))!;
        expect(plugin.trust, TrustLevel.firstParty, reason: id);
        expect(plugin.sourceKind, InstallSourceKind.bundled, reason: id);
        expect(plugin.enabled, isTrue, reason: id);
        expect(
          await store.checkFiles(
            plugin,
            InstallLayout(Directory('${tmp.path}/root')),
          ),
          isA<InstalledFilesIntact>(),
          reason: id,
        );
      }
      expect((await store.all()).map((p) => p.pluginId).toSet(), ids.toSet());
    },
  );

  test('a removed plugin is restored from the bundle and enabled', () async {
    final s = seeder();
    await s.seedOnFirstLaunch();
    for (final id in ids) {
      await db.customStatement(
        'DELETE FROM plugin_installs WHERE plugin_id = ?',
        [id],
      );
    }
    expect((await s.seedOnFirstLaunch()).results.map((r) => r.status), [
      for (final _ in ids) BundledSeedStatus.removedByUser,
    ]);

    final restored = await s.restoreBuiltIns();
    expect(restored.problems, isEmpty);
    expect(restored.results.map((r) => r.status), [
      for (final _ in ids) BundledSeedStatus.installed,
    ]);
    for (final id in ids) {
      final row = (await InstalledPluginStore(db).byId(id))!;
      expect(row.enabled, isTrue, reason: id);
      expect(row.trust, TrustLevel.firstParty, reason: id);
    }
  });
}
