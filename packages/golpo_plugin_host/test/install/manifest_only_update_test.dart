// An update that changes only the manifest takes effect at once (task 2.21 of
// add-plugin-runtime): the whole plugin host, a real QuickJS plugin and the
// real updater, with the HTTPS harness in place of the network. The bundle's
// bytes are the same in both versions, so nothing here can lean on its hash.
// Every key and certificate here is TEST ONLY.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/host_world.dart';
import '../support/https_harness.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

const _id = 'test.manifest.only';
const _api = 'api.example.org';
const _cdn = 'cdn.example.org';

/// Fetches every host named in the query, in order, and answers one title:
/// how often this runtime was called, and what each fetch came to.
const _source = '''
var calls = 0;
async function search(q, page) {
  calls++;
  const seen = ['#' + calls, 'secure:' + (typeof host.secureStorage)];
  for (const name of q.text.split(' ')) {
    try {
      const r = await host.fetch('https://' + name + '/x');
      seen.push(name + '=' + r.status);
    } catch (e) {
      seen.push(name + '=refused');
    }
  }
  return { items: [{ id: 'a', title: seen.join(' '), authors: ['A'], availability: 'free' }] };
}
async function getDetails(id) { return null; }
''';

void main() {
  late HostWorld world;
  late HttpsHarness https;

  setUp(() async {
    https = await HttpsHarness.start();
    https
      ..ok('https://$_api/x', 'api')
      ..ok('https://$_cdn/x', 'cdn');
    world = await HostWorld.create()
      ..bundledPlugins = BundledPluginMode.offer
      ..httpClientFor = (allowlist) => SecureHttpClient(
        allowlist: allowlist,
        resolver: https.resolver,
        connector: https.connector,
        trustedRootsForTesting: testCaContext(),
      );
    expect(await world.launch(), isA<PluginHostReady>());
  });

  tearDown(() async {
    await world.close();
    await https.close();
  });

  Future<InstallOutcome> install(
    String version,
    List<String> network, {
    bool secureStorage = false,
    List<Map<String, Object?>> settings = const [],
  }) async => world.ready.install(
    PackageBytesSource(
      buildZip(
        await signedPackageEntries(
          null,
          overrides: {
            'id': _id,
            'version': version,
            'capabilities': ['search'],
            'permissions': {'network': network, 'secureStorage': secureStorage},
            if (settings.isNotEmpty) 'settings': settings,
          },
          bundle: utf8.encode(_source),
        ),
      ),
      name: 'p.golpo',
    ),
    consent: (_) async => ConsentDecision.accept,
  );

  Future<void> first(List<String> network) async {
    final outcome = await install('1.0.0', network);
    expect(outcome, isA<Installed>(), reason: '$outcome');
  }

  Future<GatewayResult<PluginSearchPage>> call(String hosts) =>
      world.ready.gateway.search(_id, PluginSearchQuery(text: hosts));

  /// The title of the one result, or the error.
  Future<String> seen(String hosts) async => switch (await call(hosts)) {
    GatewaySuccess(:final value) => value.items.single.title,
    GatewayFailure(:final error) => '$error',
  };

  Future<void> update(InstallOutcome outcome, InstalledPlugin before) async {
    expect(outcome, isA<Updated>(), reason: '$outcome');
    final updated = outcome as Updated;
    expect(updated.failedHooks, isEmpty);
    expect(updated.previousFilesRemoved, isTrue);
    expect(
      updated.plugin.bundleSha256,
      before.bundleSha256,
      reason: 'only the manifest changed, or this test proves nothing',
    );
  }

  Future<InstalledPlugin> installed() async =>
      (await world.installedRows()).single;

  /// Holds the next requests to [_api] until the returned completer is done.
  (Completer<void> release, Future<void> arrived) holdApi() {
    final release = Completer<void>();
    final arrived = Completer<void>();
    https.on('https://$_api/x', (r) async {
      if (!arrived.isCompleted) arrived.complete();
      await release.future;
      r.response.write('api');
      await r.response.close();
    });
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });
    return (release, arrived.future);
  }

  test('an update that adds a host: the loaded plugin reaches it at once, from '
      'the new folder', () async {
    await first([_api]);
    expect(
      await seen('$_api $_cdn'),
      '#1 secure:undefined $_api=200 $_cdn=refused',
    );
    final before = await installed();
    await update(await install('1.1.0', [_api, _cdn]), before);
    expect(before.directory(world.ready.state.layout).existsSync(), isFalse);

    expect(
      await seen('$_api $_cdn'),
      '#1 secure:undefined $_api=200 $_cdn=200',
    );
    expect(world.ready.state.stateOf(_id), isA<PluginEnabled>());
  });

  test('an update that removes a host: the loaded plugin is refused it at '
      'once', () async {
    await first([_api, _cdn]);
    expect(await seen(_cdn), '#1 secure:undefined $_cdn=200');
    await update(await install('1.1.0', [_api]), await installed());

    expect(
      await seen('$_api $_cdn'),
      '#1 secure:undefined $_api=200 $_cdn=refused',
    );
    expect(https.requestsTo(_cdn), hasLength(1), reason: 'none after it');
  });

  test('an update of a plugin whose runtime is not loaded runs the new '
      'version', () async {
    await first([_api, _cdn]);
    await update(await install('1.1.0', [_api]), await installed());
    expect(
      await seen('$_api $_cdn'),
      '#1 secure:undefined $_api=200 $_cdn=refused',
    );
    expect(https.requestsTo(_cdn), isEmpty);
  });

  test('the host members and the settings follow the new manifest', () async {
    await first([_api]);
    expect(await seen(_api), '#1 secure:undefined $_api=200');
    await update(
      await install(
        '1.1.0',
        [_api],
        secureStorage: true,
        settings: [
          {'key': 'shelf', 'label': 'Shelf', 'type': 'string', 'default': 'a'},
        ],
      ),
      await installed(),
    );
    expect(await seen(_api), '#1 secure:object $_api=200');
    expect(world.ready.state.manifestOf(_id)!.settings.single.key, 'shelf');

    await update(await install('1.2.0', [_api]), await installed());
    expect(await seen(_api), '#1 secure:undefined $_api=200');
    expect(world.ready.state.manifestOf(_id)!.settings, isEmpty);
  });

  test('during a call: it finishes on the old version, a waiting call is '
      'refused, and a call made meanwhile runs on the new permissions '
      'only', () async {
    await first([_api, _cdn]);
    final before = await installed();
    final (release, arrived) = holdApi();
    final running = seen('$_api $_cdn');
    await arrived;
    final waiting = call(_cdn);
    final updating = install('1.1.0', [_api]);
    // The waiting call ends when the old version is replaced; the running
    // one still holds the update there.
    final refused = await waiting;
    expect(refused.errorOrNull?.code, GatewayErrorCode.unavailable);
    expect(world.ready.state.plugin(_id)!.allowlist.patterns, [
      _api,
    ], reason: 'what a new call may answer with');
    expect(
      world.ready.state.manifestOf(_id)!.version.toString(),
      '1.0.0',
      reason: 'the old version still runs, with its own declarations',
    );
    final meanwhile = seen('$_cdn $_api');
    release.complete();

    expect(await running, '#1 secure:undefined $_api=200 $_cdn=200');
    expect(await meanwhile, '#1 secure:undefined $_cdn=refused $_api=200');
    await update(await updating, before);
    expect(
      https.requestsTo(_cdn),
      hasLength(1),
      reason: "the running call's only",
    );
    expect(world.ready.state.manifestOf(_id)!.version.toString(), '1.1.0');
  });

  test('switched off while an update waits for a running call: nothing runs '
      'afterwards', () async {
    await first([_api, _cdn]);
    final (release, arrived) = holdApi();
    final running = seen(_api);
    await arrived;
    final waiting = call(_cdn);
    final updating = install('1.1.0', [_api]);
    await waiting;
    final disabling = world.ready.state.disable(_id);
    expect(world.ready.state.plugin(_id)!.enabled, isFalse);
    release.complete();
    await running;
    expect(await updating, isA<Updated>());
    expect(await disabling, isA<Disabled>());
    expect(world.ready.state.stateOf(_id), isA<PluginDisabledByUser>());
    expect(world.ready.scheduler.pluginIds, isEmpty);
    expect((await call(_cdn)).errorOrNull?.code, GatewayErrorCode.disabled);
    expect(https.requestsTo(_cdn), isEmpty);
  });

  test('an unchanged row reloads nothing and publishes nothing', () async {
    await first([_api]);
    expect(await seen(_api), startsWith('#1 '));
    final state = world.ready.state;
    final changes = <PluginStateChange>[];
    final sub = state.changes.listen(changes.add);
    addTearDown(sub.cancel);

    expect(await state.refresh(_id), isA<PluginEnabled>());
    await state.reconcile();
    expect(await state.enable(_id), isA<AlreadyEnabled>());

    // The same runtime still counts, on the same services.
    expect(await seen(_api), startsWith('#2 '));
    expect(changes, isEmpty);
  });
}
