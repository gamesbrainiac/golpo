/// Step definitions for the app wiring scenarios (add-plugin-runtime group 8,
/// written by the plan commit `plg-plan`): "Import-time metadata enrichment"
/// (`features/plugin-host-api/entry-points-metadata-enrichment.feature`) and
/// the domain half of "Plugin host in the app"
/// (`features/plugin-management/plugin-host-start.feature`).
///
/// Every phrase is a stub that throws [UnimplementedError] until the task
/// that implements its scenario (PLG-802, PLG-804, PLG-807, PLG-808)
/// replaces it. The "Plugin host in the app" steps of PLG-804 drive a real
/// [PluginHost] over the real bundled plugins ([HostWorld]); the credit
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

const _suspendedId = 'org.example.suspended';

/// The bundled plugin the user removes.
const _removedBundled = 'org.golpo.librivox';

Future<HostWorld> _hostWorld(ScenarioContext ctx) async {
  final existing = ctx['host.world'];
  if (existing is HostWorld) return existing;
  final world = await HostWorld.create();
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

  static PluginScheduler _newScheduler(LibraryDatabase db) =>
      PluginScheduler(store: LibrarySuspensionStore(db));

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

/// Every new step phrase of the app wiring features, with `{string}`,
/// `{int}` and `{double}` marking parameters. Keywords are not part of a
/// match.
const _appWiringSteps = <String>[
  'a file tagged with the author {string} is imported',
  'an enabled metadata plugin that takes {int} seconds to answer',
  'an enabled metadata plugin whose answer is held back',
  'an enabled metadata plugin whose best candidate is {string} by {string} with a cover and confidence {double}',
  'an enabled metadata plugin whose best candidate names the author {string} with confidence {double}',
  'no enrichment error is reported',
  'no later lookup is queued for that book',
  'the book has the candidate\'s cover',
  'the book is in the library before the lookup ends',
  'the book\'s author is {string}',
  'the book\'s title is {string}',
  'the enrichment queue is idle',
  'the held-back lookup returns {string} by {string} with confidence {double}',
  'the import finishes before the lookup ends',
  'the untagged file {string} is imported',
  'the user sets the book\'s author to {string}',
];

/// Registers the app wiring steps, all failing stubs for now.
void registerAppWiringSteps(StepRegistry registry) {
  for (final step in _appWiringSteps) {
    registry.define(step, (ctx, args) {
      throw UnimplementedError(step);
    });
  }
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
        // The shipped bundled packages and key are the TEST ONLY ones.
        expect(
          FolderBundledCatalog.app().index.entries.every((e) => e.placeholder),
          isTrue,
        );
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
