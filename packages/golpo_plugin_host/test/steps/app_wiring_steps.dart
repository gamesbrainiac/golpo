/// Step definitions for the app wiring scenarios (add-plugin-runtime group 8,
/// written by the plan commit `plg-plan`): "Import-time metadata enrichment"
/// (`features/plugin-host-api/entry-points-metadata-enrichment.feature`) and
/// the domain half of "Plugin host in the app"
/// (`features/plugin-management/plugin-host-start.feature`).
///
/// The enrichment phrases live in `enrichment_steps.dart` (PLG-807,
/// PLG-808). The "Plugin host in the app" steps of PLG-804 drive a real
/// [PluginHost] over the bundled plugins of [testOnlyWorld]; the credit
/// suspension scenario (PLG-802) drives the scheduler over the database
/// store, and "the plugin host starts again" restarts whichever of the two
/// the scenario built. "the device is offline" is reused from
/// `signature_steps.dart`, not redefined.
library;

import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/host_world.dart';
import '../support/older_librivox.dart';
import '../support/test_only_app.dart';

const _suspendedId = 'org.example.suspended';

/// The bundled plugin the user removes.
const _removedBundled = 'org.golpo.librivox';

Future<HostWorld> _hostWorld(ScenarioContext ctx) async {
  final existing = ctx['host.world'];
  if (existing is HostWorld) return existing;
  final world = await testOnlyWorld();
  addTearDown(world.close);
  ctx['host.world'] = world;
  return world;
}

HostWorld _startedHost(ScenarioContext ctx) {
  final world = ctx['host.world'];
  if (world is! HostWorld || world.handle == null) {
    throw StateError('no plugin host was started in this scenario');
  }
  return world;
}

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

/// What survives an app restart (the library database and the plugin's
/// files) and the current process (a scheduler over the database's
/// [LibrarySuspensionStore]).
final class _Restartable {
  _Restartable(this.db, this.bundle) : scheduler = _newScheduler(db);

  final LibraryDatabase db;
  final PluginBundle bundle;
  PluginScheduler scheduler;
  DateTime? suspendedSince;

  static PluginScheduler _newScheduler(LibraryDatabase db) => PluginScheduler(
    store: LibrarySuspensionStore(db),
    signInFlavour: SignInFlavour.open,
  );

  /// The app is quit and started again: a new scheduler, the plugin
  /// registered again, nothing kept in memory.
  Future<void> restart() async {
    await scheduler.dispose();
    scheduler = _newScheduler(db);
    await scheduler.register(bundle);
  }
}

Future<_Restartable> _suspendedPlugin(ScenarioContext ctx) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = LibraryDatabase(NativeDatabase.memory());
  for (final step in pluginLibraryFeature().steps) {
    await step.apply(_Ctx(db));
  }
  final dir = Directory.systemTemp.createTempSync('golpo-suspension-steps-');
  final file = File('${dir.path}/plugin.js')
    ..writeAsStringSync(
      'async function search(q) { return "ran"; }\n'
      'async function getDetails(id) { return "ran"; }',
    );
  final world = _Restartable(
    db,
    PluginBundle(
      pluginId: _suspendedId,
      capabilities: {PluginCapability.search},
      bundlePath: file.path,
      sha256: hexOf(const DartSha256().hashSync(file.readAsBytesSync()).bytes),
    ),
  );
  addTearDown(() async {
    await world.scheduler.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  });
  await world.scheduler.register(world.bundle);
  await world.scheduler.suspend(
    _suspendedId,
    SuspensionReason.unexplainedCreditDrop,
  );
  world.suspendedSince = world.scheduler.suspensionOf(_suspendedId)!.since;
  ctx['suspension.world'] = world;
  return world;
}

_Restartable _world(ScenarioContext ctx) =>
    ctx['suspension.world'] as _Restartable;

/// Registers the app wiring steps.
void registerAppWiringSteps(StepRegistry registry) {
  _registerBuiltInUpdateSteps(registry);
  registry
    ..given('a plugin suspended after an unexplained credit drop', (
      ctx,
      args,
    ) async {
      await _suspendedPlugin(ctx);
    })
    ..when('the plugin host starts again', (ctx, args) async {
      final host = ctx['host.world'];
      if (host is HostWorld) {
        await host.restart();
      } else {
        await _world(ctx).restart();
      }
    })
    ..given('the plugin host has seeded the bundled plugins', (
      ctx,
      args,
    ) async {
      final world = await _hostWorld(ctx);
      final handle = await world.launch();
      expect(handle, isA<PluginHostReady>(), reason: '$handle');
      final seeding = (handle as PluginHostReady).seeding!;
      expect(seeding.problems, isEmpty);
      for (final id in bundledPluginIds) {
        expect(seeding.of(id)!.status, BundledSeedStatus.installed);
        expect(world.ready.state.stateOf(id), isA<PluginEnabled>());
      }
    })
    ..given('the user removes a seeded bundled plugin', (ctx, args) async {
      final world = _startedHost(ctx);
      expect(await world.ready.remove(_removedBundled), isA<Removed>());
      expect(await world.ready.installed.byId(_removedBundled), isNull);
    })
    ..then('that bundled plugin is not installed again', (ctx, args) async {
      final world = _startedHost(ctx);
      final handle = world.handle;
      expect(handle, isA<PluginHostReady>(), reason: '$handle');
      final seeding = (handle! as PluginHostReady).seeding!;
      expect(
        seeding.of(_removedBundled)!.status,
        BundledSeedStatus.removedByUser,
      );
      expect(await world.ready.installed.byId(_removedBundled), isNull);
      expect(world.ready.state.stateOf(_removedBundled), isNull);
      expect(world.ready.scheduler.pluginIds, isNot(contains(_removedBundled)));
      // The other bundled plugin is untouched.
      for (final id in bundledPluginIds.where((i) => i != _removedBundled)) {
        expect(world.ready.state.stateOf(id), isA<PluginEnabled>());
      }
    })
    ..then('the built-in plugin entries list it as removed by the user', (
      ctx,
      args,
    ) async {
      // What the Plugins screens derive their built-in entries from: listed
      // by the catalog, seeded once, not installed now.
      final host = _startedHost(ctx).ready;
      final listed = {for (final p in await host.catalog.packages()) p.id};
      expect(listed, contains(_removedBundled));
      expect(await host.seeds.all(), contains(_removedBundled));
      expect(await host.installed.byId(_removedBundled), isNull);
    })
    ..given(
      'a release build whose bundled plugins are signed with the development key',
      (ctx, args) async {
        final world = await _hostWorld(ctx);
        world.productBuild = true;
        // Every package it bundles is signed with a key that is public.
        final packages = await world.catalog.packages();
        expect(packages.map((p) => p.id), bundledPluginIds);
        for (final package in packages) {
          expect(testOnlyKeyIds, contains(await signerOf(package)));
        }
      },
    )
    ..when('the plugin host starts', (ctx, args) async {
      await (await _hostWorld(ctx)).launch();
    })
    ..then('no plugin is installed or loaded', (ctx, args) async {
      final world = _startedHost(ctx);
      expect(await world.installedRows(), isEmpty);
      expect(await BundledSeedStore(world.db).all(), isEmpty);
      expect(world.root.existsSync(), isFalse);
      // No host objects exist, so no runtime can be loaded.
      expect(() => world.host!.scheduler, throwsStateError);
    })
    ..then('the plugin host is unavailable with the reason {string}', (
      ctx,
      args,
    ) async {
      final handle = _startedHost(ctx).handle;
      expect(handle, isA<PluginHostUnavailable>(), reason: '$handle');
      expect((handle! as PluginHostUnavailable).reason, args[0]);
    })
    ..then('the plugin is still suspended with the same reason', (
      ctx,
      args,
    ) async {
      final world = _world(ctx);
      final suspension = world.scheduler.suspensionOf(_suspendedId);
      expect(suspension, isNotNull);
      expect(suspension!.reason, SuspensionReason.unexplainedCreditDrop);
      expect(suspension.since.isAtSameMomentAs(world.suspendedSince!), isTrue);
      await expectLater(
        world.scheduler.call(_suspendedId, 'search', args: ['x']),
        throwsA(
          isA<PluginSuspended>().having(
            (e) => e.reason,
            'reason',
            SuspensionReason.unexplainedCreditDrop,
          ),
        ),
      );
    })
    ..then('the plugin runs again only after the user re-enables it', (
      ctx,
      args,
    ) async {
      final world = _world(ctx);
      expect(await world.scheduler.resume(_suspendedId), isTrue);
      expect(
        await world.scheduler.call(_suspendedId, 'search', args: ['x']),
        'ran',
      );
      // The re-enabling is stored: another restart does not suspend again.
      await world.restart();
      expect(world.scheduler.suspensionOf(_suspendedId), isNull);
    });
}

/// TEST ONLY key values the user "entered" in the older version.
const _torboxKey = 'TEST-KEY';
const _premiumizeKey = 'TEST-KEY-B';

/// A built-in plugin whose newer version asks for any-website access
/// (NET-102; allow-any-host D11), over the shipped LibriVox package.
void _registerBuiltInUpdateSteps(StepRegistry registry) {
  registry
    ..given(
      'the built-in LibriVox plugin from before it asked for any website, '
      'with a setting and a key the user entered',
      (ctx, args) async {
        final world = await _hostWorld(ctx);
        await world.launch();
        final host = world.ready;
        expect(await host.remove(librivoxId), isA<Removed>());
        final outcome = await host.install(
          BundledPluginSource(await olderLibrivox()),
          consent: (_) async => ConsentDecision.accept,
        );
        expect(outcome, isA<Installed>(), reason: '$outcome');
        await host.settings.set(librivoxId, 'downloadRoute', 'torbox');
        await host.secretSettings.write(librivoxId, 'torboxApiKey', _torboxKey);
        await host.secretSettings.write(
          librivoxId,
          'premiumizeApiKey',
          _premiumizeKey,
        );
      },
    )
    ..define('the app launches with the version that asks for any website', (
      ctx,
      args,
    ) async {
      final handle = await _startedHost(ctx).restart() as PluginHostReady;
      final result = handle.seeding!.of(librivoxId)!;
      expect(result.status, BundledSeedStatus.updateHandled);
      expect(result.outcome, isA<InstallCancelled>());
    })
    ..then('the older version is still installed and enabled', (
      ctx,
      args,
    ) async {
      final host = _startedHost(ctx).ready;
      final row = (await host.installed.byId(librivoxId))!;
      expect(row.version, olderLibrivoxVersion);
      expect(row.manifest.permissions.network, isNot(contains('*')));
      expect(host.state.stateOf(librivoxId), isA<PluginEnabled>());
    })
    ..then('the app offers the newer built-in version', (ctx, args) async {
      expect(await _startedHost(ctx).ready.bundledUpdates(), {
        librivoxId: await shippedLibrivoxVersion(),
      });
    })
    ..when('the user approves the update of the built-in plugin', (
      ctx,
      args,
    ) async {
      final asked = <ConsentRequest>[];
      ctx['builtin.asked'] = asked;
      final outcome = await _startedHost(ctx).ready.updateBundled(
        librivoxId,
        consent: (r) async {
          asked.add(r);
          return ConsentDecision.accept;
        },
      );
      expect(outcome, isA<Updated>(), reason: '$outcome');
    })
    ..then('the user was asked about any-website access only', (ctx, args) {
      final request = (ctx['builtin.asked']! as List<ConsentRequest>).single;
      final update = request.update!;
      expect(update.fullConsent, isFalse);
      expect(update.installedVersion, olderLibrivoxVersion);
      expect(update.diff.addedNetworkDomains, ['*']);
      expect(update.diff.addedCapabilities, isEmpty);
      expect(update.diff.removedNetworkDomains, isEmpty);
      expect(update.diff.secureStorageGained, isFalse);
    })
    ..then('the newer built-in version is installed and enabled', (
      ctx,
      args,
    ) async {
      final host = _startedHost(ctx).ready;
      final row = (await host.installed.byId(librivoxId))!;
      expect(row.version, await shippedLibrivoxVersion());
      expect(row.manifest.permissions.network, contains('*'));
      expect(host.state.stateOf(librivoxId), isA<PluginEnabled>());
      expect(await host.bundledUpdates(), isEmpty);
    })
    ..then('the setting and the key are kept', (ctx, args) async {
      final host = _startedHost(ctx).ready;
      expect(await host.settings.valuesFor(librivoxId), {
        'downloadRoute': 'torbox',
      });
      expect(
        await host.secretSettings.read(librivoxId, 'torboxApiKey'),
        _torboxKey,
      );
      expect(
        await host.secretSettings.read(librivoxId, 'premiumizeApiKey'),
        _premiumizeKey,
      );
    });
}
