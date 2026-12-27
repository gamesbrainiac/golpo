// The plugin host as one object (task 8.4 of add-plugin-runtime; design
// "App wiring", W1, W2, W5): composition, the start sequence over the real
// shipped key, revocation list and bundled plugins, restarts over the same
// database and files, the development-key refusal in product builds, removal
// and disposal. Every key here is a TEST ONLY key.
import 'dart:async';
import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:test/test.dart';

import '../support/host_world.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

const _storing = '''
async function search(q, page) {
  await host.storage.set('seen', q.text);
  return { items: [] };
}
async function getDetails(id) { return null; }
''';

/// A shared dispatcher whose answers the test releases.
final class _HeldShared implements HostDispatcher {
  final held = <Completer<Object?>>[];

  @override
  Future<Object?> dispatch(HostRequest request) {
    final c = Completer<Object?>();
    held.add(c);
    return c.future;
  }
}

void main() {
  late HostWorld world;

  setUp(() async {
    world = await HostWorld.create();
  });

  tearDown(() async {
    await world.close();
  });

  group('start', () {
    test('a first start seeds both bundled plugins, enabled and registered, '
        'after the revocation list is applied', () async {
      final handle = await world.launch();
      expect(handle, isA<PluginHostReady>(), reason: '$handle');
      final ready = handle as PluginHostReady;
      expect(ready.revocation.load.snapshot, isNotNull);
      expect(ready.seeding!.problems, isEmpty);
      expect(ready.seeding!.results.map((r) => (r.pluginId, r.status)), [
        for (final id in bundledPluginIds) (id, BundledSeedStatus.installed),
      ]);
      final host = ready.host;
      for (final id in bundledPluginIds) {
        expect(host.state.stateOf(id), isA<PluginEnabled>(), reason: id);
        expect(host.gateway.plugins.plugin(id)!.enabled, isTrue, reason: id);
        expect(host.scheduler.pluginIds, contains(id));
        expect(host.state.manifestOf(id)!.id, id);
      }
      expect(world.problems, isEmpty);
    });

    test('start runs once: a second call returns the same handle', () async {
      final host = world.newHost();
      world.host = host;
      final a = host.start();
      final b = host.start();
      expect(identical(a, b), isTrue);
      expect(identical(await a, await b), isTrue);
    });

    test('nothing can reach the gateway before the start has finished', () {
      final host = world.newHost();
      world.host = host;
      expect(() => host.gateway, throwsStateError);
      expect(() => host.state, throwsStateError);
    });

    test('a later start does not seed again and keeps the plugins', () async {
      await world.launch();
      final handle = await world.restart() as PluginHostReady;
      expect(
        handle.seeding!.results.map((r) => r.status),
        everyElement(BundledSeedStatus.current),
      );
      expect(
        (await world.installedRows()).map((p) => p.pluginId).toSet(),
        bundledPluginIds.toSet(),
      );
    });

    test('an unreadable shipped revocation list keeps the last good one in '
        'force', () async {
      await world.launch();
      await world.host!.dispose();
      final host = PluginHost(
        database: world.db,
        root: world.root,
        firstPartyKeys: () async =>
            FirstPartyKeys.parse(shippedKeyBytes(), productBuild: false),
        revocationList: () async => throw StateError('no asset'),
        catalog: FolderBundledCatalog.app(),
        secureStore: world.secureStore,
        signInPresenter: NoSignInPresenter(),
        appVersion: '1.0.0',
        productBuild: false,
        onProblem: (m, [e, s]) => world.problems.add(m),
      );
      world.host = host;
      final handle = await host.start();
      expect(handle, isA<PluginHostReady>());
      // The database still holds the list a previous launch verified: the
      // last good list keeps applying.
      for (final id in bundledPluginIds) {
        expect(host.state.stateOf(id), isA<PluginEnabled>());
      }
      expect(world.problems, contains(startsWith('The shipped revocation')));
    });
  });

  group('offered plugins', () {
    const id = 'org.golpo.librivox';

    test('a host that offers starts without a plugin, installs the one the '
        'user accepts and keeps a removed one removed', () async {
      world.bundledPlugins = BundledPluginMode.offer;
      final first = await world.launch() as PluginHostReady;
      expect(first.seeding!.problems, isEmpty);
      expect(await world.installedRows(), isEmpty);
      expect(world.ready.scheduler.pluginIds, isEmpty);

      final asked = <ConsentRequest>[];
      Future<ConsentDecision> accept(ConsentRequest r) async {
        asked.add(r);
        return ConsentDecision.accept;
      }

      final result = await world.ready.installOffered(id, consent: accept);
      expect(result.status, BundledSeedStatus.installed);
      expect(asked.single.pluginId, id);
      expect(world.ready.state.stateOf(id), isA<PluginEnabled>());
      expect(world.ready.scheduler.pluginIds, [id]);

      await world.restart();
      expect(world.ready.state.stateOf(id), isA<PluginEnabled>());

      expect(await world.ready.remove(id), isA<Removed>());
      final again = await world.restart() as PluginHostReady;
      expect(again.seeding!.of(id)!.status, BundledSeedStatus.offered);
      expect(await world.installedRows(), isEmpty);
    });

    test('the host refuses a stranger\'s package with a bundled id', () async {
      world.bundledPlugins = BundledPluginMode.offer;
      await world.launch();
      final bytes = buildZip(
        await signedPackageEntries(null, overrides: {'id': id}),
      );
      final outcome = await world.ready.install(
        PackageBytesSource(bytes, name: 'p.golpo'),
        consent: (_) async => fail('asked'),
      );
      expect(outcome, isA<ReservedPluginId>());
      expect(await world.installedRows(), isEmpty);
    });

    test('the default is to seed', () {
      world.host = world.newHost();
      expect(world.host!.bundledPlugins, BundledPluginMode.seed);
      final bare = PluginHost(
        database: world.db,
        root: world.root,
        firstPartyKeys: () async => throw StateError('not started'),
        revocationList: () async => null,
        catalog: FolderBundledCatalog.app(),
        secureStore: world.secureStore,
        signInPresenter: NoSignInPresenter(),
        appVersion: '1.0.0',
      );
      expect(bare.bundledPlugins, BundledPluginMode.seed);
    });
  });

  group('without a verified revocation list', () {
    test('a fresh device installs nothing and runs nothing', () async {
      final host = PluginHost(
        database: world.db,
        root: world.root,
        firstPartyKeys: () async =>
            FirstPartyKeys.parse(shippedKeyBytes(), productBuild: false),
        revocationList: () async => null,
        catalog: FolderBundledCatalog.app(),
        secureStore: world.secureStore,
        signInPresenter: NoSignInPresenter(),
        appVersion: '1.0.0',
        productBuild: false,
        onProblem: (m, [e, s]) => world.problems.add(m),
      );
      world.host = host;
      final handle = await host.start() as PluginHostReady;
      expect(handle.seeding!.problems.length, bundledPluginIds.length);
      expect(await world.installedRows(), isEmpty);
      expect(host.scheduler.pluginIds, isEmpty);
      expect(world.problems, isNotEmpty);
    });
  });

  group('release builds', () {
    test('the TEST ONLY key refused by the loader makes the host '
        'unavailable and installs nothing', () async {
      world.productBuild = true;
      final handle = await world.launch();
      expect(handle, isA<PluginHostUnavailable>());
      expect((handle as PluginHostUnavailable).reason, releaseKeyRefusedReason);
      expect(handle.error, isA<PlaceholderFirstPartyKeyError>());
      expect(await world.installedRows(), isEmpty);
      expect(world.root.existsSync(), isFalse);
      expect(() => world.host!.scheduler, throwsStateError);
    });

    test('the TEST ONLY key handed over by a careless loader is refused '
        'too', () async {
      world
        ..productBuild = true
        ..keys = () async =>
            FirstPartyKeys.parse(shippedKeyBytes(), productBuild: false);
      final handle = await world.launch();
      expect((handle as PluginHostUnavailable).reason, releaseKeyRefusedReason);
      expect(await world.installedRows(), isEmpty);
    });

    test('plugins installed by a debug build are not loaded by a release '
        'build with the TEST ONLY key', () async {
      await world.launch();
      await world.host!.dispose();
      world.productBuild = true;
      final handle = await world.launch();
      expect(handle, isA<PluginHostUnavailable>());
    });

    test('keys that cannot be read make the host unavailable', () async {
      world.keys = () async => throw const FirstPartyKeysException('bad');
      final handle = await world.launch();
      expect((handle as PluginHostUnavailable).reason, keysUnreadableReason);
      expect(world.problems, isNotEmpty);
    });
  });

  group('removal', () {
    test('a removed bundled plugin stays removed after a restart until '
        'restored', () async {
      await world.launch();
      const id = 'org.golpo.librivox';
      expect(await world.ready.remove(id), isA<Removed>());
      expect(world.ready.state.stateOf(id), isNull);
      expect(world.ready.scheduler.pluginIds, isNot(contains(id)));

      final handle = await world.restart() as PluginHostReady;
      expect(handle.seeding!.of(id)!.status, BundledSeedStatus.removedByUser);
      expect(await world.ready.installed.byId(id), isNull);
      expect(await world.ready.seeds.isSeeded(id), isTrue);

      final restored = await world.ready.restoreBuiltIns();
      expect(restored.of(id)!.status, BundledSeedStatus.installed);
      expect(world.ready.state.stateOf(id), isA<PluginEnabled>());
    });

    test('removing a plugin wipes what it stored through the host', () async {
      await world.launch();
      final fp = await TestSigningKey.fromLabel(firstPartyLabel);
      final bytes = buildZip(
        await signedPackageEntries(
          fp,
          overrides: {
            'id': 'test.host.storing',
            'apiVersion': '1.0',
            'version': '1.0.0',
            'capabilities': ['search'],
          },
          bundle: utf8.encode(_storing),
        ),
      );
      final host = world.ready;
      final outcome = await host.install(
        PackageBytesSource(bytes, name: 'p.golpo'),
        consent: (_) async => ConsentDecision.accept,
      );
      expect(outcome, isA<Installed>(), reason: '$outcome');
      expect(host.state.stateOf('test.host.storing'), isA<PluginEnabled>());
      final result = await host.gateway.search(
        'test.host.storing',
        const PluginSearchQuery(text: 'kept'),
      );
      expect(
        result,
        isA<GatewaySuccess<PluginSearchPage>>(),
        reason: '$result',
      );
      Future<int> rows() async =>
          (await world.db
                  .customSelect(
                    "SELECT 1 FROM plugin_kv WHERE plugin_id = 'test.host.storing'",
                  )
                  .get())
              .length;
      expect(await rows(), 1);

      expect(await host.remove('test.host.storing'), isA<Removed>());
      expect(await rows(), 0);
      final refused = await host.gateway.search(
        'test.host.storing',
        const PluginSearchQuery(text: 'x'),
      );
      expect(
        (refused as GatewayFailure<PluginSearchPage>).error.code,
        GatewayErrorCode.notInstalled,
      );
    });

    test('the services directory reports when a forgotten plugin\'s host '
        'work has ended', () async {
      final shared = _HeldShared();
      final table = GatewayPluginTable()
        ..put(
          GatewayPlugin(
            pluginId: 'a.b',
            capabilities: const {},
            allowlist: DomainAllowlist.parse(const []),
          ),
        );
      final changes = StreamController<PluginStateChange>.broadcast();
      final directory = HostServicesDirectory(
        plugins: table,
        records: (_) async => null,
        changes: changes.stream,
        shared: shared,
        appVersion: '1.0.0',
      );
      addTearDown(() async {
        await directory.dispose();
        await changes.close();
      });
      final call = directory.dispatch(
        HostRequest(
          pluginId: 'a.b',
          callId: 1,
          entryPoint: 'search',
          requestId: 1,
          member: 'storage.set',
          args: const ['k', 'v'],
          cancellation: HostCallCancellation(),
        ),
      );
      unawaited(call.then((_) {}, onError: (Object _) {}));
      directory.forget('a.b');
      // The request itself fails at once ...
      await expectLater(call, throwsA(isA<HostCallError>()));
      // ... but the shared service is still writing.
      var settled = false;
      unawaited(directory.settled('a.b').then((_) => settled = true));
      await pumpEventQueue();
      expect(settled, isFalse);
      shared.held.single.complete(null);
      await pumpEventQueue();
      expect(settled, isTrue);
      await directory.settled('never.called');
    });
  });

  group('dispose', () {
    test('unloads every runtime and closes the host', () async {
      await world.launch();
      final host = world.ready;
      final scheduler = host.scheduler;
      await host.dispose();
      expect(() => host.gateway, throwsStateError);
      expect(
        () => scheduler.call('org.golpo.librivox', 'search'),
        throwsA(anything),
      );
      await host.dispose(); // idempotent
    });

    test(
      'a host disposed while it starts reports that it was closed',
      () async {
        final host = world.newHost();
        world.host = host;
        final started = host.start();
        await host.dispose();
        final handle = await started;
        expect((handle as PluginHostUnavailable).reason, hostClosedReason);
      },
    );
  });
}
