/// Steps of the cookie isolation scenario (task PLG-305; plugin-host-api
/// spec, "Fetch limits and isolation"): two plugins fetch through real
/// `PluginFetchService`s and one `PluginCookieStore` on an in-memory library
/// database, against the hermetic HTTPS harness (`test/support/
/// https_harness.dart`), so the cookie travels the real client path.
library;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';

/// The value plugin A's cookie carries.
const _cookieValue = 'bdd-session-3c91f7a2e84b';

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
  _World(this.harness, this.store, this.host);
  final HttpsHarness harness;
  final PluginCookieStore store;

  /// The host both plugins may fetch from.
  final String host;
  final services = <String, PluginFetchService>{};

  PluginFetchService service(String plugin) => services.putIfAbsent(
    plugin,
    () => PluginFetchService(
      pluginId: plugin,
      client: harness.client([host]),
      appVersion: '1.0.0',
      hooks: store.jarFor(plugin),
      resultLimitBytes: null,
    ),
  );

  Future<void> fetch(String plugin, String url) async {
    final uri = Uri.parse(url);
    if (!harness.routes.containsKey('${uri.host}${uri.path}')) {
      harness.ok('https://${uri.host}${uri.path}', 'ok');
    }
    await service(plugin).fetch([url], HostCallCancellation());
  }
}

_World _world(ScenarioContext ctx) => ctx['cookies.world']! as _World;

/// Registers the cookie steps.
void registerCookieJarSteps(StepRegistry registry) {
  registry
    ..given(
      'plugin {string} and plugin {string} are both allowed to fetch from '
      '{string}',
      (ctx, args) async {
        driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
        final harness = await HttpsHarness.start();
        addTearDown(harness.close);
        final db = LibraryDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        for (final step in pluginLibraryFeature().steps) {
          await step.apply(_MigrationContext(db));
        }
        ctx['cookies.world'] = _World(
          harness,
          PluginCookieStore(db),
          args[2]! as String,
        );
      },
    )
    ..given('plugin {string} is sent a cookie by {string}', (ctx, args) async {
      final w = _world(ctx);
      final host = args[1]! as String;
      w.harness.on('https://$host/login', (r) {
        r.response.headers.add('set-cookie', 'session=$_cookieValue; Path=/');
        r.response.write('welcome');
        return r.response.close();
      });
      await w.fetch(args[0]! as String, 'https://$host/login');
      final stored = await w.store
          .jarFor(args[0]! as String)
          .readForHost(Uri.parse('https://$host/'));
      expect(stored.map((c) => c.name), ['session']);
    })
    ..when('plugin {string} fetches {string}', (ctx, args) async {
      await _world(ctx).fetch(args[0]! as String, args[1]! as String);
    })
    ..then('the request from plugin {string} carries no cookie from plugin '
        '{string}', (ctx, args) async {
      final w = _world(ctx);
      final request = w.harness.requests.last;
      expect(request.header('cookie'), isNull);
      expect(request.headers.toString(), isNot(contains(_cookieValue)));
      // The cookie is still plugin A's: it is sent when A fetches again.
      await w.fetch(args[1]! as String, 'https://${request.host}/');
      expect(w.harness.requests.last.header('cookie'), contains(_cookieValue));
    });
}
