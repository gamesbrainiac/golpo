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

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel;
import 'package:test/test.dart';

import '../support/host_world.dart';
import '../support/install_residue.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

const _librivox = 'org.golpo.librivox';
const _openLibrary = 'org.golpo.openlibrary';
const _newInUpdate = 'org.golpo.new-in-update';

const _routeKey = 'downloadRoute';
const _secretKey = 'torboxApiKey';
const _secretValue = 'TEST-ONLY-store-edition-key';

/// The packages of an app build: the shipped ones, with [changed] replacing
/// or following them.
final class _Build implements BundledPluginCatalog {
  _Build(this.changed);

  final List<BundledPluginPackage> changed;

  @override
  Future<List<BundledPluginPackage>> packages() async {
    final ids = {for (final p in changed) p.id};
    return [
      for (final p in await FolderBundledCatalog.app().packages())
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
  final world = await HostWorld.create();
  addTearDown(world.close);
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
        expect({
          for (final p in await store.world.installedRows()) p.pluginId,
        }, bundledPluginIds.toSet()..remove(_openLibrary));
      },
    );

  // Stubs (task 2.1); task 2.5 (OSP-205) replaces them.
  for (final step in const [
    'Project Gutenberg is offered and not installed',
    'the store edition was launched for the first time',
    'a book is imported into the store edition',
    'Open Library is not installed and is offered',
    'no request is made to Open Library from the store edition',
    'a backup made in an installation with plugins',
    'the backup is imported into the store edition',
    'the books, progress and bookmarks of the backup appear',
  ]) {
    registry.define(step, (ctx, args) => throw UnimplementedError(step));
  }
}
