/// Steps of "Plugins of the store edition"
/// (`features/plugin-management/store-edition-plugins.feature`; the change
/// `open-store-plugins`, design D3 and D5): a real [PluginHost] over the
/// shipped bundled plugins ([HostWorld]) that offers them
/// ([BundledPluginMode.offer]), as the app passes it in the store edition.
///
/// A store installation from before the change got its plugins at its first
/// start, so the update scenarios begin with a host that seeds. Values are
/// placeholders, never a real key.
library;

import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel;
import 'package:test/test.dart';

import '../support/install_residue.dart';
import '../support/package_signer.dart';
import '../support/test_only_app.dart';
import '../support/zip_builder.dart';

const _librivox = 'org.golpo.librivox';
const _openLibrary = 'org.golpo.openlibrary';
const _gutenberg = 'org.golpo.gutenberg';
const _newInUpdate = 'org.golpo.new-in-update';

const _routeKey = 'downloadRoute';
const _secretKey = 'torboxApiKey';
const _secretValue = 'TEST-ONLY-store-edition-key';

/// Creates a feature's tables on the scenario's database, as the app does when
/// it opens the library.
final class _Tables implements MigrationContext {
  _Tables(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [
    for (final r
        in await db
            .customSelect(
              sql,
              variables: [for (final v in parameters) Variable<Object>(v)],
            )
            .get())
      r.data,
  ];
}

/// The packages of an app build: those of [testOnlyWorld], with [changed]
/// replacing or following them.
final class _Build implements BundledPluginCatalog {
  _Build(this.changed);

  final List<BundledPluginPackage> changed;

  @override
  Future<List<BundledPluginPackage>> packages() async {
    final ids = {for (final p in changed) p.id};
    return [
      for (final p in await TestOnlyBundledCatalog().packages())
        if (!ids.contains(p.id)) p,
      ...changed,
    ];
  }

  @override
  Future<Set<String>> reservedIds() async => {
    for (final p in await packages()) p.id,
  };
}

Future<BundledPluginPackage> _entry(
  String id, {
  required String signerLabel,
}) async {
  final bytes = buildZip(
    await signedPackageEntries(
      await TestSigningKey.fromLabel(signerLabel),
      overrides: {'id': id, 'version': '1.0.0'},
    ),
  );
  return BundledPluginPackage(
    id: id,
    version: '1.0.0',
    open: () => Stream.value(bytes),
  );
}

/// The scenario's device.
final class _Store {
  _Store(this.world);

  final HostWorld world;
  final asked = <ConsentRequest>[];
  var httpClients = 0;
  BundledSeedResult? result;
  InstallState? before;

  Future<ConsentDecision> accept(ConsentRequest request) async {
    asked.add(request);
    return ConsentDecision.accept;
  }

  Future<void> launch([
    BundledPluginMode mode = BundledPluginMode.offer,
  ]) async {
    world.bundledPlugins = mode;
    expect(await world.restart(), isA<PluginHostReady>());
  }

  Future<void> installLibriVox() async {
    result = await world.ready.installOffered(_librivox, consent: accept);
    expect(result!.status, BundledSeedStatus.installed);
  }

  Future<void> expectOffered(String id) async {
    final seeding = (world.handle! as PluginHostReady).seeding!;
    expect(seeding.problems, isEmpty);
    expect(seeding.of(id)!.status, BundledSeedStatus.offered);
    expect(await world.ready.installed.byId(id), isNull);
    expect(world.ready.state.stateOf(id), isNull);
    expect(world.ready.scheduler.pluginIds, isNot(contains(id)));
  }
}

Future<_Store> _device(ScenarioContext ctx) async {
  final world = await testOnlyWorld();
  addTearDown(world.close);
  // A development app always has it, also while the repository holds the
  // bundle of a release.
  if (!bundledPluginIds.contains(_gutenberg)) {
    world.catalog = _Build([
      await _entry(_gutenberg, signerLabel: firstPartyLabel),
    ]);
  }
  final store = _Store(world);
  world.httpClientFor = (allowlist) {
    store.httpClients++;
    return SecureHttpClient(allowlist: allowlist);
  };
  ctx['store.edition'] = store;
  return store;
}

_Store _store(ScenarioContext ctx) => ctx['store.edition']! as _Store;

/// Registers the store edition steps.
void registerStoreEditionSteps(StepRegistry registry) {
  registry
    ..define(
      'a fresh installation of the store edition',
      (ctx, args) => _device(ctx),
    )
    ..define('the store edition launches', (ctx, args) => _store(ctx).launch())
    ..define('the store edition has no plugin installed', (ctx, args) async {
      final store = _store(ctx);
      expect(await store.world.installedRows(), isEmpty);
      for (final id in bundledPluginIds) {
        await store.expectOffered(id);
      }
    })
    ..define('no plugin code runs and no request is made for a plugin', (
      ctx,
      args,
    ) {
      final store = _store(ctx);
      expect(store.world.ready.scheduler.pluginIds, isEmpty);
      expect(store.httpClients, 0, reason: 'no client was even made');
    })
    ..define(
      'an offered entry whose package is not signed by the first-party key',
      (ctx, args) async {
        final store = await _device(ctx);
        store.world.catalog = _Build([
          await _entry(_librivox, signerLabel: pinnedLabel),
        ]);
        await store.launch();
        store.before = await InstallState.capture(
          store.world.root,
          store.world.db,
        );
      },
    )
    ..define('the user installs that offered entry', (ctx, args) async {
      final store = _store(ctx);
      store.result = await store.world.ready.installOffered(
        _librivox,
        consent: store.accept,
      );
    })
    ..define('the offered install is refused before the consent screen', (
      ctx,
      args,
    ) {
      final store = _store(ctx);
      expect(store.result!.status, BundledSeedStatus.notFirstParty);
      expect(store.asked, isEmpty);
    })
    ..define('nothing of the offered package is stored', (ctx, args) async {
      final store = _store(ctx);
      await expectNoResidue(store.world.root, store.world.db, store.before!);
      expect(store.world.secureStore.items, isEmpty);
    })
    ..define('a store installation with LibriVox installed', (ctx, args) async {
      final store = await _device(ctx);
      await store.launch();
      await store.installLibriVox();
    })
    ..define('the user removes LibriVox and restarts the store edition', (
      ctx,
      args,
    ) async {
      final store = _store(ctx);
      expect(await store.world.ready.remove(_librivox), isA<Removed>());
      await store.launch();
    })
    ..define(
      'LibriVox is offered and not installed',
      (ctx, args) => _store(ctx).expectOffered(_librivox),
    )
    ..define('a store installation from which the user removed LibriVox', (
      ctx,
      args,
    ) async {
      final store = await _device(ctx);
      await store.launch();
      await store.installLibriVox();
      final host = store.world.ready;
      await host.settings.set(_librivox, _routeKey, 'torbox');
      await host.secretSettings.write(_librivox, _secretKey, _secretValue);
      expect(await host.remove(_librivox), isA<Removed>());
      store.asked.clear();
    })
    ..define(
      'the user installs LibriVox from the offered plugins',
      (ctx, args) => _store(ctx).installLibriVox(),
    )
    ..define('the consent screen was shown for LibriVox', (ctx, args) {
      final request = _store(ctx).asked.single;
      expect(request.pluginId, _librivox);
      expect(request.trust, TrustLevel.firstParty);
      expect(request.requiresRiskAcknowledgement, isFalse);
    })
    ..define('LibriVox starts with its default settings and no stored key', (
      ctx,
      args,
    ) async {
      final store = _store(ctx);
      final host = store.world.ready;
      expect(host.state.stateOf(_librivox), isA<PluginEnabled>());
      // No value of the user's: every declared default applies.
      expect(await host.settings.valuesFor(_librivox), isEmpty);
      expect(await host.secretSettings.isSet(_librivox, _secretKey), isFalse);
      expect(store.world.secureStore.items, isEmpty);
    })
    ..define(
      'a store installation with LibriVox installed and "Download from" set '
      'to TorBox',
      (ctx, args) async {
        final store = await _device(ctx);
        await store.launch(BundledPluginMode.seed);
        final host = store.world.ready;
        await host.settings.set(_librivox, _routeKey, 'torbox');
        await host.secretSettings.write(_librivox, _secretKey, _secretValue);
      },
    )
    ..define('the store edition is updated and launched', (ctx, args) async {
      final store = _store(ctx);
      store.world.catalog = _Build([
        await _entry(_newInUpdate, signerLabel: firstPartyLabel),
      ]);
      await store.launch();
    })
    ..define(
      'LibriVox is still installed and enabled with the same settings and '
      'stored key',
      (ctx, args) async {
        final host = _store(ctx).world.ready;
        expect(host.state.stateOf(_librivox), isA<PluginEnabled>());
        expect((await host.settings.valuesFor(_librivox))[_routeKey], 'torbox');
        expect(
          await host.secretSettings.read(_librivox, _secretKey),
          _secretValue,
        );
        expect(_store(ctx).asked, isEmpty, reason: 'no consent again');
      },
    )
    ..define('a store installation from which the user removed Open Library', (
      ctx,
      args,
    ) async {
      final store = await _device(ctx);
      await store.launch(BundledPluginMode.seed);
      expect(await store.world.ready.remove(_openLibrary), isA<Removed>());
    })
    ..define(
      'Open Library is offered and not installed',
      (ctx, args) => _store(ctx).expectOffered(_openLibrary),
    )
    ..define(
      'a plugin that is new in the update is offered and not installed',
      (ctx, args) async {
        final store = _store(ctx);
        await store.expectOffered(_newInUpdate);
        expect(
          {for (final p in await store.world.installedRows()) p.pluginId},
          {_librivox, _gutenberg},
        );
      },
    );

  registry
    ..define(
      'Project Gutenberg is offered and not installed',
      (ctx, args) => _store(ctx).expectOffered(_gutenberg),
    )
    ..define(
      'a finished build whose bundle holds a signed Project Gutenberg package',
      (ctx, args) async {
        final catalog = FolderBundledCatalog.finishedApp();
        final held = catalog.index.entries.singleWhere(
          (e) => e.id == _gutenberg,
        );
        expect(held.placeholder, isFalse);
        // (a release bundle, as the app has after a release, has no file)
        expect(
          File('${catalog.dir.path}/${held.file}').existsSync(),
          bundledPluginIds.contains(_gutenberg),
        );
        (await _device(ctx)).world.catalog = catalog;
      },
    )
    ..define('Project Gutenberg is neither installed nor offered', (
      ctx,
      args,
    ) async {
      final store = _store(ctx);
      final seeding = (store.world.handle! as PluginHostReady).seeding!;
      expect(seeding.problems, isEmpty);
      expect(seeding.of(_gutenberg), isNull);
      expect(seeding.of(_librivox)!.status, BundledSeedStatus.offered);
      expect(await store.world.installedRows(), isEmpty);
      final asked = await store.world.ready.installOffered(
        _gutenberg,
        consent: store.accept,
      );
      expect(asked.status, BundledSeedStatus.notBundled);
      expect(store.asked, isEmpty);
    })
    ..define('the store edition was launched for the first time', (
      ctx,
      args,
    ) async {
      final world = await OpenLibraryWorld.start(
        bundledPlugins: BundledPluginMode.offer,
      );
      addTearDown(world.close);
      ctx['store.library'] = world;
    })
    ..define('a book is imported into the store edition', (ctx, args) async {
      final world = ctx['store.library']! as OpenLibraryWorld;
      await world.importAndEnrich('Dracula', author: 'Bram Stoker');
    })
    ..define('Open Library is not installed and is offered', (ctx, args) async {
      final world = ctx['store.library']! as OpenLibraryWorld;
      expect(await world.device.installedRows(), isEmpty);
      final seeding = await world.host.restoreBuiltIns();
      expect(seeding.of(_openLibrary)!.status, BundledSeedStatus.offered);
      expect(await world.device.installedRows(), isEmpty);
    })
    ..define('no request is made to Open Library from the store edition', (
      ctx,
      args,
    ) {
      final world = ctx['store.library']! as OpenLibraryWorld;
      expect(world.https.requests, isEmpty);
    })
    ..define('a backup made in an installation with plugins', (
      ctx,
      args,
    ) async {
      final lab = await SecretLeakLab.create();
      addTearDown(lab.dispose);
      final host = PluginHost(
        database: lab.db,
        root: Directory('${lab.dir.path}/plugins'),
        firstPartyKeys: () async =>
            FirstPartyKeys.ofApp(shippedKeyBytes(), productBuild: false),
        revocationList: () async => shippedRevocationBytes(),
        catalog: FolderBundledCatalog.app(),
        secureStore: lab.keychain,
        signInPresenter: NoSignInPresenter(),
        signInFlavour: SignInFlavour.open,
        appVersion: '1.0.0',
        productBuild: false,
      );
      expect(await host.start(), isA<PluginHostReady>());
      await host.settings.set(_librivox, _routeKey, 'torbox');
      await host.dispose();
      expect(
        await InstalledPluginStore(lab.db).all(),
        hasLength(bundledPluginIds.length),
      );

      await lab.addLibraryContent();
      final book = (await DriftLibraryRepository(
        lab.db,
        features: lab.features,
      ).listChildren(null)).single;
      final progress = DriftProgressStore(lab.db);
      await progress.setPosition(book.id, 42000);
      await progress.flush();
      await DriftBookmarkStore(lab.db).insert(
        bookId: book.id,
        positionMs: 12000,
        createdAt: DateTime.utc(2026, 12, 24),
        kind: BookmarkKind.manual,
        note: 'the beacon',
      );
      ctx['store.backup'] = await lab.exportBackup();
    })
    ..define('the backup is imported into the store edition', (
      ctx,
      args,
    ) async {
      final store = _store(ctx);
      final db = store.world.db;
      final playback = playbackLibraryFeature(database: () => db);
      for (final step in playback.steps) {
        await step.apply(_Tables(db));
      }
      await store.launch();
      final features = LibraryFeatureRegistry()
        ..register(playback)
        ..register(pluginLibraryFeature())
        ..register(companionLibraryFeature(database: () => db));
      final sections = BackupSectionRegistry();
      features.registerBackupSections(sections);
      final storage = Directory('${store.world.tmp.path}/storage')
        ..createSync();
      final result =
          await BackupImporter(
            database: db,
            storage: StorageResolver(FixedStorageRoot(storage.path)),
            fileSystem: const IoImportFileSystem(),
            registry: sections,
            features: features,
            progress: DriftProgressStore(db),
            inflater: createIoZipInflater,
          ).import(
            const IoImportFileSystem(),
            (ctx['store.backup']! as File).path,
            mode: BackupImportMode.merge,
          );
      expect(result, isA<BackupImported>(), reason: '$result');
      // Nor does the next start install what the backup knew of.
      await store.launch();
    })
    ..define('the books, progress and bookmarks of the backup appear', (
      ctx,
      args,
    ) async {
      final db = _store(ctx).world.db;
      final book = (await DriftLibraryRepository(db).listChildren(null)).single;
      expect(book.title, 'Beacon Second Reader');
      final progress = await DriftProgressStore(db).getProgress(book.id);
      expect(progress?.positionMs, 42000);
      final marks = await DriftBookmarkStore(db).list(book.id);
      expect(marks.map((b) => (b.positionMs, b.note)), [(12000, 'the beacon')]);
    });
}
