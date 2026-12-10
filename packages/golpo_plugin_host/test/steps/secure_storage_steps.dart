/// Steps of the secure-storage scenarios (task PLG-307; plugin-host-api
/// spec, "Private secure storage" and "Secure storage absent without
/// permission"). Plugins run in the real QuickJS runtime; their host
/// requests go through a `HostServiceRouter` to a real
/// `PluginSecureStorageService` over the in-memory keystore. Every other
/// host member the router knows (`storage.*`) is recorded, so a scenario can
/// show that a value went nowhere else.
///
/// "it is undefined" reads what "the plugin reads {string}" (in
/// `host_object_steps.dart`) stored; "it receives null" reads the
/// scenario's `result` and `call.error`, the convention of the key-value
/// storage steps (PLG-306), so both services share it.
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _token = 'tok-refresh-5f1c2a9e7b';

/// `search(src)` runs [src] as the body of an async function; the account
/// entry points are stubs.
const _runner = r'''
async function search(src) {
  return await (0, eval)('(async function () {' + src + '\n})')();
}
async function getDetails(id) { return id; }
async function signIn() { return null; }
async function signOut() { return null; }
async function getAccount() { return { signedIn: false }; }
async function acquire() { return null; }
''';

/// One scenario's secure store, service and router.
final class _World {
  _World() {
    router
      ..addAll(service.handlers)
      ..addAll({
        for (final m in const [
          'storage.get',
          'storage.set',
          'storage.remove',
          'storage.keys',
        ])
          m: (r) async {
            storageRequests.add(r);
            return null;
          },
      });
  }

  final store = InMemorySecureKeyValueStore();
  final secrets = InMemorySecretRegistry();
  late final service = PluginSecureStorageService(
    store: store,
    secrets: secrets,
  );
  final router = HostServiceRouter();
  final storageRequests = <HostRequest>[];
  final _dir = Directory.systemTemp.createTempSync('golpo-secure-steps-');
  var _n = 0;

  /// Runs [body] in a fresh plugin [pluginId] that has the secure-storage
  /// permission (and, with [account], the account capability).
  Future<Object?> run(
    String pluginId,
    String body, {
    bool account = false,
  }) async {
    final file = File('${_dir.path}/p${_n++}.js')..writeAsStringSync(_runner);
    final rt = PluginRuntime(
      PluginBundle(
        pluginId: pluginId,
        capabilities: {
          PluginCapability.search,
          if (account) PluginCapability.account,
        },
        bundlePath: file.path,
        sha256: hexOf(
          const DartSha256().hashSync(file.readAsBytesSync()).bytes,
        ),
        apiVersion: const ApiVersion(1, 0),
        secureStorage: true,
      ),
      hostDispatcher: router,
    );
    try {
      await rt.load();
      return await rt.call('search', [body]);
    } finally {
      await rt.dispose();
    }
  }

  void dispose() => _dir.deleteSync(recursive: true);
}

_World _world(ScenarioContext ctx) {
  final existing = ctx['secure.world'];
  if (existing is _World) return existing;
  final w = _World();
  addTearDown(w.dispose);
  ctx['secure.world'] = w;
  return w;
}

/// A manifest id for a plugin a scenario names with one word.
String _id(String name) => 'org.example.$name';

void _expect(bool ok, String message) {
  if (!ok) throw StateError(message);
}

/// Registers the secure-storage steps.
void registerSecureStorageSteps(StepRegistry registry) {
  registry
    ..define('a plugin without the {string} permission', (ctx, args) {
      final permission = args[0]! as String;
      if (permission != 'secureStorage') {
        throw UnimplementedError('permission $permission');
      }
      ctx['secureStorage'] = false;
    })
    ..define('it is undefined', (ctx, args) {
      final read = ctx['read'];
      _expect(
        read is Map && read['type'] == 'undefined',
        'Expected undefined, read $read',
      );
    })
    ..define('an account plugin with the {string} permission', (ctx, args) {
      _expect(args[0] == 'secureStorage', 'unexpected permission ${args[0]}');
      ctx['secure.plugin'] = _id('account');
    })
    ..define('the plugin sets the secure key {string} to a token', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final key = args[0]! as String;
      ctx['secure.key'] = key;
      await w.run(
        ctx['secure.plugin']! as String,
        'await host.secureStorage.set(${_js(key)}, ${_js(_token)});',
        account: true,
      );
    })
    ..define('the value is stored in the platform secure store', (ctx, args) {
      final w = _world(ctx);
      final name = securePluginItemKey(
        ctx['secure.plugin']! as String,
        ctx['secure.key']! as String,
      );
      _expect(
        w.store.items[name] == _token,
        'The secure store has no token under $name',
      );
    })
    ..define('the value is not in the app database or plugin storage', (
      ctx,
      args,
    ) {
      final w = _world(ctx);
      // The service's only persistence is the secure store (it has no
      // database handle), and the plugin's call reached no other service.
      _expect(
        w.storageRequests.isEmpty,
        'Plugin storage was called: ${w.storageRequests.length} requests',
      );
      final holding = [
        for (final e in w.store.items.entries)
          if (e.value.contains(_token)) e.key,
      ];
      _expect(
        holding.length == 1,
        'The token is held by ${holding.length} secure-store items',
      );
    })
    ..define('plugin {string} has stored the secure key {string}', (
      ctx,
      args,
    ) async {
      final w = _world(ctx);
      final id = _id(args[0]! as String);
      ctx['secure.owner'] = id;
      await w.run(
        id,
        'await host.secureStorage.set(${_js(args[1])}, ${_js(_token)});',
      );
      _expect(
        await w.service.get(id, args[1]) == _token,
        'Plugin $id did not store its token',
      );
    })
    ..define(
      'a different plugin with secure storage reads the secure key {string}',
      (ctx, args) async {
        final w = _world(ctx);
        final other = _id('other');
        _expect(other != ctx['secure.owner'], 'not a different plugin');
        ctx['call.error'] = null;
        ctx['result'] = await w.run(
          other,
          'return await host.secureStorage.get(${_js(args[0])});',
        );
      },
    )
    ..define('it receives null', (ctx, args) {
      expect(ctx['call.error'], isNull);
      expect(ctx['result'], isNull);
    });
}

/// [value] (a string) as a JavaScript string literal.
String _js(Object? value) => jsonEncode(value! as String);
