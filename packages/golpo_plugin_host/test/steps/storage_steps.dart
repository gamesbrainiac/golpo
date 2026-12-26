/// Steps of the private key-value storage scenarios (task PLG-306;
/// plugin-host-api spec, "Private key-value storage"), run against a real
/// `PluginStorageService` on a library database file in a temporary
/// directory, called through a `HostServiceRouter` exactly as the runtime
/// does. "The app restarts" closes and reopens that file.
///
/// "it receives null", "the call rejects with plugin-fault reason {string}"
/// and "the app restarts" are generic: they read the scenario's `result`,
/// `call.error` and the world, so other host services can reuse them.
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/runtime/host_work.dart';
import 'package:test/test.dart';

/// The plugin of steps that say "the plugin".
const _thePlugin = 'org.example.storage';

final class _MigrationContext implements MigrationContext {
  _MigrationContext(this.db);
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

final class _World {
  _World(this.file);
  final File file;
  late LibraryDatabase db;
  late HostServiceRouter router;

  Future<void> open({required bool migrate}) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase(file));
    if (migrate) {
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_MigrationContext(db));
      }
    }
    router = HostServiceRouter()..addAll(PluginStorageService(db).hostMembers);
  }

  /// The app restarts: the database closes and the file is opened again.
  Future<void> restart() async {
    await db.close();
    await open(migrate: false);
  }

  Future<Object?> call(
    String plugin,
    String member,
    List<Object?> args,
  ) async => _value(
    await router.dispatch(
      HostRequest(
        pluginId: plugin,
        callId: 1,
        entryPoint: 'search',
        requestId: 1,
        member: member,
        args: List.unmodifiable(args),
        cancellation: HostCallCancellation(),
      ),
    ),
  );

  /// Every key and value of [plugin].
  Future<Map<String, Object?>> snapshot(String plugin) async => {
    for (final k in (await call(plugin, 'storage.keys', []))! as List)
      k as String: await call(plugin, 'storage.get', [k]),
  };
}

/// What the plugin receives: a large answer comes already encoded.
Object? _value(Object? answer) => answer is EncodedHostResult
    ? (jsonDecode(answer.json) as List).single
    : answer;

Future<_World> _world(ScenarioContext ctx) async {
  final existing = ctx['storage.world'];
  if (existing is _World) return existing;
  final dir = Directory.systemTemp.createTempSync('golpo-storage-');
  final world = _World(File('${dir.path}/library.db'));
  await world.open(migrate: true);
  addTearDown(() async {
    await world.db.close();
    dir.deleteSync(recursive: true);
  });
  ctx['storage.world'] = world;
  return world;
}

/// Runs [body], keeping a host error as the scenario's `call.error`.
Future<void> _attempt(
  ScenarioContext ctx,
  Future<Object?> Function() body,
) async {
  ctx['call.error'] = null;
  try {
    ctx['result'] = await body();
  } on HostCallError catch (e) {
    ctx['call.error'] = e;
  }
}

/// Registers the key-value storage steps.
void registerStorageSteps(StepRegistry registry) {
  registry
    ..define('the plugin stores the key {string} with the value {string}', (
      ctx,
      args,
    ) async {
      final w = await _world(ctx);
      await w.call(_thePlugin, 'storage.set', [args[0], args[1]]);
    })
    ..define('the app restarts', (ctx, args) async {
      final world = ctx['storage.world'];
      // Other capabilities register their own restart as `restartApp`.
      final restart = ctx['restartApp'];
      if (world is _World) {
        await world.restart();
      } else if (restart is Future<void> Function()) {
        await restart();
      } else {
        throw UnimplementedError('the app restarts: no restartable service');
      }
    })
    ..define('reading the key {string} from storage resolves to {string}', (
      ctx,
      args,
    ) async {
      final w = await _world(ctx);
      expect(await w.call(_thePlugin, 'storage.get', [args[0]]), args[1]);
    })
    ..define('plugin {string} has stored the key {string}', (ctx, args) async {
      final w = await _world(ctx);
      await w.call(args[0]! as String, 'storage.set', [args[1], 'stored']);
    })
    ..define('plugin {string} reads the key {string} from storage', (
      ctx,
      args,
    ) async {
      final w = await _world(ctx);
      await _attempt(
        ctx,
        () => w.call(args[0]! as String, 'storage.get', [args[1]]),
      );
    })
    ..define('it receives null', (ctx, args) {
      expect(ctx['call.error'], isNull);
      expect(ctx['result'], isNull);
    })
    ..define('a plugin whose storage holds data close to the {int} MB limit', (
      ctx,
      args,
    ) async {
      final w = await _world(ctx);
      final limit = (args[0]! as int) * 1024 * 1024;
      expect(limit, pluginStorageQuotaBytes);
      // Ten entries of equal size, leaving 1,000 bytes of room.
      final cost = (limit - 1000) ~/ 10;
      for (var i = 0; i < 10; i++) {
        // Entry cost: key (2 bytes) + quotes (2) + overhead + the text.
        final text = 'x' * (cost - 2 - 2 - storageEntryOverheadBytes);
        await w.call(_thePlugin, 'storage.set', ['k$i', text]);
      }
      ctx['storage.before'] = await w.snapshot(_thePlugin);
    })
    ..define('a set would take its storage above {int} MB', (ctx, args) async {
      final w = await _world(ctx);
      await _attempt(
        ctx,
        () => w.call(_thePlugin, 'storage.set', ['extra', 'y' * 2000]),
      );
    })
    ..define('the call rejects with plugin-fault reason {string}', (ctx, args) {
      final error = ctx['call.error'];
      expect(error, isA<HostCallError>(), reason: 'the call did not fail');
      error as HostCallError;
      expect(error.code, 'plugin-fault');
      expect(error.reason, args[0]);
    })
    ..define('the existing data is unchanged', (ctx, args) async {
      final w = await _world(ctx);
      expect(await w.snapshot(_thePlugin), ctx['storage.before']);
    });
}
