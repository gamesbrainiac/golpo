/// Steps of "Audnexus is offered in the open edition only"
/// (`features/plugin-management/open-edition-only-plugins.feature`; the change
/// `complete-book-details`, design D8): a real [PluginHost] over the shipped
/// bundled plugins, seeding them as the app does in Golpo Open.
///
/// "a fresh installation of the store edition" and "the store edition
/// launches" are those of `store_edition_steps.dart`.
library;

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel;
import 'package:test/test.dart';

import '../support/package_signer.dart';
import '../support/test_only_app.dart';
import 'store_edition_steps.dart' show storeEditionWorld;

const _librivox = 'org.golpo.librivox';
const _openLibrary = 'org.golpo.openlibrary';
const _audnexus = 'org.golpo.audnexus';
const _regionKey = 'region';
const _region = 'uk';

/// The app from before it had Audnexus: neither its list nor its rules know
/// the id.
final class _BeforeAudnexus implements BundledPluginCatalog {
  @override
  Future<List<BundledPluginPackage>> packages() =>
      TestOnlyBundledCatalog().packages();

  @override
  Future<Set<String>> reservedIds() async => {
    for (final p in await packages()) p.id,
  };
}

/// The app's plugins, with an Audnexus newer than any installed one.
final class _NewerAudnexus implements BundledPluginCatalog {
  static const version = '99.0.0';

  final _app = TestOnlyBundledCatalog(openEdition: true);

  @override
  Future<List<BundledPluginPackage>> packages() async => [
    for (final p in await _app.packages())
      if (p.id == _audnexus) await _newer(p) else p,
  ];

  Future<BundledPluginPackage> _newer(BundledPluginPackage package) async {
    final bytes = await signPackageAgain(
      package.open(),
      await TestSigningKey.fromLabel(firstPartyLabel),
      version: version,
    );
    return BundledPluginPackage(
      id: package.id,
      version: version,
      name: package.name,
      description: package.description,
      open: () => Stream.value(bytes),
    );
  }

  @override
  Future<Set<String>> reservedIds() => _app.reservedIds();
}

HostWorld _open(ScenarioContext ctx) => ctx['open.edition']! as HostWorld;

Future<HostWorld> _device(ScenarioContext ctx) async {
  final world = await testOnlyWorld();
  addTearDown(world.close);
  ctx['open.edition'] = world;
  return world;
}

BundledSeedResult? _seeded(HostWorld world, String id) =>
    (world.handle! as PluginHostReady).seeding!.of(id);

/// The bundled Audnexus package as somebody else's: signed with another key.
Future<InstallSource> _fromFile() async {
  final package = (await TestOnlyBundledCatalog(
    openEdition: true,
  ).packages()).singleWhere((p) => p.id == _audnexus);
  return PackageBytesSource(
    await signPackageAgain(
      package.open(),
      await TestSigningKey.fromLabel(pinnedLabel),
    ),
    name: 'audnexus.golpo',
  );
}

/// Registers the steps.
void registerOpenEditionOnlySteps(StepRegistry registry) {
  registry
    ..define('a fresh installation of Golpo Open', (ctx, args) => _device(ctx))
    ..define('Golpo Open launches', (ctx, args) async {
      final world = _open(ctx);
      if (world.catalog is! _NewerAudnexus) {
        world.catalog = TestOnlyBundledCatalog(openEdition: true);
      }
      expect(await world.restart(), isA<PluginHostReady>());
      expect((world.handle! as PluginHostReady).seeding!.problems, isEmpty);
    })
    ..define('LibriVox and Open Library are installed', (ctx, args) {
      final world = _open(ctx);
      for (final id in [_librivox, _openLibrary]) {
        expect(world.ready.state.stateOf(id), isA<PluginEnabled>());
      }
    })
    ..define('Audnexus is offered and not installed', (ctx, args) async {
      final world = _open(ctx);
      expect(_seeded(world, _audnexus)!.status, BundledSeedStatus.offered);
      expect(await world.ready.installed.byId(_audnexus), isNull);
      expect(world.ready.scheduler.pluginIds, isNot(contains(_audnexus)));
    })
    ..define('an installation of Golpo Open from before it had Audnexus', (
      ctx,
      args,
    ) async {
      final world = (await _device(ctx))..catalog = _BeforeAudnexus();
      expect(await world.launch(), isA<PluginHostReady>());
      expect(_seeded(world, _audnexus), isNull);
    })
    ..define('restoring the built-in plugins does not install Audnexus', (
      ctx,
      args,
    ) async {
      final world = _open(ctx);
      final report = await world.ready.restoreBuiltIns();
      expect(report.of(_audnexus)!.status, BundledSeedStatus.offered);
      expect(await world.ready.installed.byId(_audnexus), isNull);
    })
    ..define('the user installed Audnexus from a file and changed its region', (
      ctx,
      args,
    ) async {
      final host = _open(ctx).ready;
      final outcome = await host.install(
        await _fromFile(),
        consent: (_) async => ConsentDecision.accept,
      );
      expect(outcome, isA<Installed>(), reason: '$outcome');
      await host.settings.set(_audnexus, _regionKey, _region);
    })
    ..define('there is one Audnexus, enabled and with the changed region', (
      ctx,
      args,
    ) async {
      final world = _open(ctx);
      expect(_seeded(world, _audnexus)!.status, BundledSeedStatus.current);
      // Install on the entry, if the screen still had the button.
      final again = await world.ready.installOffered(
        _audnexus,
        consent: (_) async => fail('nothing is asked'),
      );
      expect(again.status, BundledSeedStatus.current);
      final rows = (await world.installedRows()).where(
        (p) => p.pluginId == _audnexus || p.manifest.name == 'Audnexus',
      );
      expect(rows.single.sourceKind, InstallSourceKind.file);
      expect(world.ready.state.stateOf(_audnexus), isA<PluginEnabled>());
      expect(
        (await world.ready.settings.valuesFor(_audnexus))[_regionKey],
        _region,
      );
    })
    ..define('Golpo Open has a newer Audnexus', (ctx, args) {
      _open(ctx).catalog = _NewerAudnexus();
    })
    ..define('the user updates Audnexus', (ctx, args) async {
      ctx['open.update'] = await _open(ctx).ready.updateBundled(
        _audnexus,
        consent: (_) async => fail('nothing is asked'),
      );
    })
    ..define('the update is refused, and the message says to remove the '
        'installed plugin first and that its settings are lost', (ctx, args) {
      final outcome = ctx['open.update'];
      expect(outcome, isA<UpdateRefused>());
      expect(
        (outcome! as UpdateRefused).reason,
        UpdateRefusal.differentPublisher,
      );
      expect(
        (outcome as UpdateRefused).userMessage,
        "This update is from a different publisher: it is Golpo's own, and "
        'the installed plugin is not. To change to it, remove the installed '
        "plugin first and then install Golpo's. The settings of the installed "
        'plugin are lost.',
      );
    })
    ..define('the installed Audnexus and its region are unchanged', (
      ctx,
      args,
    ) async {
      final world = _open(ctx);
      final row = (await world.ready.installed.byId(_audnexus))!;
      expect(row.sourceKind, InstallSourceKind.file);
      expect(row.version, isNot(_NewerAudnexus.version));
      expect(world.ready.state.stateOf(_audnexus), isA<PluginEnabled>());
      expect(
        (await world.ready.settings.valuesFor(_audnexus))[_regionKey],
        _region,
      );
    })
    ..define("after removing it the user can install Golpo's Audnexus, "
        'without the region', (ctx, args) async {
      final world = _open(ctx);
      expect(await world.ready.remove(_audnexus), isA<Removed>());
      final result = await world.ready.installOffered(
        _audnexus,
        consent: (_) async => ConsentDecision.accept,
      );
      expect(result.outcome, isA<Installed>(), reason: '${result.outcome}');
      final row = (await world.ready.installed.byId(_audnexus))!;
      expect(row.version, _NewerAudnexus.version);
      expect(
        (await world.ready.settings.valuesFor(_audnexus))[_regionKey],
        isNot(_region),
      );
    })
    ..define('its list of plugins names Audnexus', (ctx, args) {
      final catalog = FolderBundledCatalog.app();
      expect(catalog.index.entries.map((e) => e.id), contains(_audnexus));
      storeEditionWorld(ctx).catalog = catalog;
    })
    ..define('Audnexus is neither installed nor offered', (ctx, args) async {
      final world = storeEditionWorld(ctx);
      expect(_seeded(world, _librivox)!.status, BundledSeedStatus.offered);
      expect(_seeded(world, _audnexus), isNull);
      final asked = await world.ready.installOffered(
        _audnexus,
        consent: (_) async => fail('nothing is asked'),
      );
      expect(asked.status, BundledSeedStatus.notBundled);
      expect(await world.installedRows(), isEmpty);
    });
}
