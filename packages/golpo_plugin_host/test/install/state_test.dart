// Tests for plugin states, enable/disable with in-flight cancellation and the
// "Needs update" state (task 5.8 of add-plugin-runtime): real installed
// QuickJS plugins, through the real installer, scheduler and gateway, over an
// in-memory database and temporary directories.
//
// Every key here is a TEST ONLY key (tools/plugin-fixtures labels).
//
// Determinism: host requests are answered only when the test says so and
// waits are on events (dispatcher arrivals, observer events, futures). The
// few "nothing happens afterwards" checks give the system a generous quiet
// period after the event that would have caused it.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel;
import 'package:test/test.dart';

import '../support/package_signer.dart';
import '../support/zip_builder.dart';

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

/// A CPU budget no test reaches: only a cancel stops a loop.
const _endless = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(seconds: 120),
);

/// `ok` answers; `wait` makes two host requests in a row (the second proves
/// plugin code ran after the first); `loop` never returns.
const _source = '''
var n = 0;
async function search(q, page) {
  n++;
  switch (q.text) {
    case 'ok': return { items: [{ id: 'a' + n, title: 'T', authors: ['A'], availability: 'free' }] };
    case 'wait': { await host.fetch('first'); await host.fetch('after'); return { items: [] }; }
    case 'loop': while (true) {}
  }
  return { items: [] };
}
async function getDetails(id) { return null; }
''';

/// Answers host requests only when the test says so.
final class _Held implements HostDispatcher {
  final requests = <HostRequest>[];
  final _held = <HostRequest, Completer<Object?>>{};
  final _arrived = StreamController<HostRequest>.broadcast();

  @override
  Future<Object?> dispatch(HostRequest request) {
    requests.add(request);
    final c = Completer<Object?>();
    _held[request] = c;
    _arrived.add(request);
    return c.future;
  }

  List<HostRequest> of(String id) => [
    for (final r in requests)
      if (r.pluginId == id) r,
  ];

  void answer(HostRequest r, Object? value) {
    final c = _held[r]!;
    if (!c.isCompleted) c.complete(value);
  }

  Future<HostRequest> waitFor(String id, [int count = 1]) async {
    if (of(id).length < count) {
      await _arrived.stream.firstWhere((_) => of(id).length >= count);
    }
    return of(id)[count - 1];
  }
}

final class _Observer extends PluginCallObserver {
  _Observer(this.started);
  final List<String> started;
  final _seen = StreamController<void>.broadcast();
  int ended = 0;

  @override
  void callStarted(int callId, String entryPoint) {
    started.add(entryPoint);
    _seen.add(null);
  }

  @override
  void callEnded(int callId) => ended++;

  Future<void> waitStarted(List<String> list, int count) async {
    while (list.length < count) {
      await _seen.stream.first;
    }
  }
}

const _quiet = Duration(milliseconds: 150);

Future<void> _settleQuietly() => Future<void>.delayed(_quiet);

Future<ConsentDecision> _accept(ConsentRequest _) async =>
    ConsentDecision.accept;

void main() {
  late TestSigningKey fp;
  late TestSigningKey pub;
  late FirstPartyKeys firstParty;

  late Directory tmp;
  late Directory root;
  late LibraryDatabase db;
  late _Held dispatcher;
  late Map<String, List<String>> started;
  late Map<String, _Observer> observers;
  late PluginScheduler scheduler;
  late PluginStateService service;
  late PluginGateway gateway;
  late InstalledPluginStore store;
  late InstallLayout layout;
  late List<PluginScheduler> extraSchedulers;
  var n = 0;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    fp = await TestSigningKey.fromLabel(firstPartyLabel);
    pub = await TestSigningKey.fromLabel(pinnedLabel);
    firstParty = FirstPartyKeys.of([fp.key], productBuild: false);
  });

  PluginScheduler newScheduler() => PluginScheduler(
    observerFor: (id) => observers.putIfAbsent(
      id,
      () => _Observer(started.putIfAbsent(id, () => [])),
    ),
    // The test hosts of other API versions (see `newService`) run plugins
    // that declare a newer API on the one real API surface.
    runtimeFactory: (bundle, observer) => PluginRuntime(
      PluginBundle(
        pluginId: bundle.pluginId,
        capabilities: bundle.capabilities,
        bundlePath: bundle.bundlePath,
        sha256: bundle.sha256,
        networkDomains: bundle.networkDomains,
        secureStorage: bundle.secureStorage,
      ),
      limits: _endless,
      hostDispatcher: dispatcher,
      observer: observer,
      signInFlavour: SignInFlavour.open,
    ),
    signInFlavour: SignInFlavour.open,
  );

  PluginStateService newService(
    PluginScheduler s, {
    HostApiSupport host = hostSupportedApi,
  }) => PluginStateService(
    store: store,
    layout: layout,
    scheduler: s,
    hostApi: host,
  );

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('golpo-state-');
    root = Directory('${tmp.path}/root')..createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    dispatcher = _Held();
    started = {};
    observers = {};
    extraSchedulers = [];
    scheduler = newScheduler();
    store = InstalledPluginStore(db);
    layout = InstallLayout(root);
    service = newService(scheduler);
    gateway = PluginGateway(scheduler: scheduler, plugins: service);
  });

  tearDown(() async {
    await service.dispose();
    await scheduler.dispose();
    for (final s in extraSchedulers) {
      await s.dispose();
    }
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  PluginInstaller installer([
    HostApiSupport host = const HostApiSupport(major: 1, minor: 5),
  ]) => PluginInstaller(
    db: db,
    trustStore: TrustStore(db, firstParty: firstParty),
    root: root,
    hostApi: host,
  );

  /// Installs a signed package for a fresh (or given) id.
  Future<InstalledPlugin> install({
    String? id,
    String api = '1.0',
    String version = '1.0.0',
    String source = _source,
    HostApiSupport host = const HostApiSupport(major: 1, minor: 5),
  }) async {
    final bytes = buildZip(
      await signedPackageEntries(
        pub,
        overrides: {
          'id': id ?? 'test.state.p${n++}',
          'apiVersion': api,
          'version': version,
          'capabilities': ['search'],
        },
        bundle: utf8.encode(source),
      ),
    );
    final outcome = await installer(host)
        .install(PackageBytesSource(bytes, name: 'p.golpo'), consent: _accept);
    expect(outcome, isA<Installed>(), reason: '$outcome');
    return (outcome as Installed).plugin;
  }

  /// An installed, reconciled plugin.
  Future<String> ready({String? id}) async {
    final plugin = await install(id: id);
    await service.refresh(plugin.pluginId);
    return plugin.pluginId;
  }

  Future<GatewayResult<PluginSearchPage>> search(String id, String text) =>
      gateway.search(id, PluginSearchQuery(text: text));

  Future<Object?> settle(Future<Object?> f) =>
      f.then<Object?>((v) => v, onError: (Object e) => e);

  Future<Object?> callSearch(String id, String text) => settle(
    scheduler.call(
      id,
      'search',
      args: [
        {'text': text},
        null,
      ],
    ),
  );

  GatewayErrorCode? codeOf(GatewayResult<PluginSearchPage> r) =>
      r.errorOrNull?.code;

  Future<List<Map<String, Object?>>> rows(String table) async => [
    for (final r in await db.customSelect('SELECT * FROM $table').get()) r.data,
  ];

  Future<bool> enabledColumn(String id) async =>
      (await db
              .customSelect(
                'SELECT enabled FROM plugin_installs WHERE plugin_id = ?',
                variables: [Variable<String>(id)],
              )
              .getSingle())
          .read<int>('enabled') ==
      1;

  group('disable', () {
    test('during a call blocked on a host request cancels it, aborts the '
        'request and runs no plugin code afterwards', () async {
      final id = await ready();
      final call = search(id, 'wait');
      final first = await dispatcher.waitFor(id);
      expect(first.cancellation.isCancelled, isFalse);

      expect(await service.disable(id), isA<Disabled>());

      // Disable returned: the call is over with the documented error, the
      // fetch was aborted and the runtime is gone.
      final result = await call;
      expect(codeOf(result), GatewayErrorCode.disabled);
      expect(result.errorOrNull!.reason, isNull);
      expect(first.cancellation.isCancelled, isTrue);
      expect(scheduler.pluginIds, isNot(contains(id)));
      expect(scheduler.stateOf(id), isNull);

      // A late answer to the aborted request reaches nothing: the plugin
      // never makes its second request.
      dispatcher.answer(first, null);
      await _settleQuietly();
      expect(dispatcher.of(id), hasLength(1));
      expect(started[id], ['search']);
    });

    test('during a long running call (interpreter busy) stops the '
        'plugin', () async {
      final id = await ready();
      final call = callSearch(id, 'loop');
      await observers[id]!.waitStarted(started[id]!, 1);

      await service.disable(id);

      expect(await call, isA<PluginNotInstalled>());
      expect(scheduler.stateOf(id), isNull);
      await _settleQuietly();
      expect(started[id], hasLength(1));
    });

    test('fails queued calls without starting them', () async {
      final id = await ready();
      final running = callSearch(id, 'wait');
      await dispatcher.waitFor(id);
      final queued = [for (var i = 0; i < 3; i++) callSearch(id, 'ok')];
      expect(scheduler.queuedCalls(id), 3);

      await service.disable(id);

      expect(await running, isA<PluginNotInstalled>());
      for (final q in queued) {
        expect(await q, isA<PluginNotInstalled>());
      }
      await _settleQuietly();
      expect(started[id], hasLength(1), reason: 'queued calls never ran');
      expect(dispatcher.of(id), hasLength(1));
    });

    test('the gateway refuses new calls at once, before disable completes, '
        'and nothing slips in against a flooding caller', () async {
      final id = await ready();
      // Warm: the plugin answers.
      expect(codeOf(await search(id, 'ok')), isNull);

      var issued = 0;
      var issuedWhenDisabled = -1;
      var stop = false;
      final results = <int, GatewayResult<PluginSearchPage>>{};
      final flood = () async {
        while (!stop) {
          final i = ++issued;
          results[i] = await search(id, 'ok');
          await Future<void>.delayed(Duration.zero);
        }
      }();
      // Let the flood run a little.
      while (issued < 5) {
        await Future<void>.delayed(Duration.zero);
      }

      issuedWhenDisabled = issued;
      final disabling = service.disable(id);
      // Not awaited yet: the gateway already refuses.
      final immediate = await search(id, 'ok');
      expect(codeOf(immediate), GatewayErrorCode.disabled);
      expect(service.statusOf(id)!.state, isA<PluginDisabledByUser>());

      await disabling;
      final startedAtReturn = started[id]!.length;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      stop = true;
      await flood;

      // Every call issued after disable() was invoked was refused; none
      // started in the plugin after disable returned.
      for (var i = issuedWhenDisabled + 2; i <= issued; i++) {
        expect(
          codeOf(results[i]!),
          GatewayErrorCode.disabled,
          reason: 'call $i was issued after disable()',
        );
      }
      await _settleQuietly();
      expect(started[id], hasLength(startedAtReturn));
      expect(scheduler.stateOf(id), isNull);
    });

    test('is idempotent and persists the choice', () async {
      final id = await ready();
      expect(await service.disable(id), isA<Disabled>());
      expect(await enabledColumn(id), isFalse);
      expect(await service.disable(id), isA<AlreadyDisabled>());
      final both = await Future.wait([
        service.disable(id),
        service.disable(id),
      ]);
      expect(both, everyElement(isA<AlreadyDisabled>()));
      expect(service.stateOf(id), isA<PluginDisabledByUser>());
      expect(await service.disable('test.state.nope'), isA<PluginUnknown>());
    });

    test('a disabled plugin stays disabled after a restart', () async {
      final id = await ready();
      await service.disable(id);
      final s2 = newScheduler();
      extraSchedulers.add(s2);
      final restarted = newService(s2);
      final report = await restarted.reconcile();
      expect(report[id], isA<PluginDisabledByUser>());
      expect(s2.pluginIds, isEmpty);
      await restarted.dispose();
    });

    test('two plugins are independent', () async {
      final a = await ready();
      final b = await ready();
      final callA = search(a, 'wait');
      final callB = search(b, 'wait');
      final reqA = await dispatcher.waitFor(a);
      final reqB = await dispatcher.waitFor(b);

      await service.disable(a);

      expect(codeOf(await callA), GatewayErrorCode.disabled);
      expect(reqA.cancellation.isCancelled, isTrue);
      // B is untouched and finishes its call normally.
      expect(reqB.cancellation.isCancelled, isFalse);
      expect(service.stateOf(b), isA<PluginEnabled>());
      dispatcher.answer(reqB, null);
      final second = await dispatcher.waitFor(b, 2);
      dispatcher.answer(second, null);
      expect(codeOf(await callB), isNull);
    });
  });

  group('enable', () {
    test('restores calls with a fresh runtime', () async {
      final id = await ready();
      await service.disable(id);
      expect(codeOf(await search(id, 'ok')), GatewayErrorCode.disabled);

      expect(await service.enable(id), isA<Enabled>());

      expect(service.stateOf(id), isA<PluginEnabled>());
      expect(await enabledColumn(id), isTrue);
      expect(scheduler.pluginIds, contains(id));
      expect(codeOf(await search(id, 'ok')), isNull);
      expect(await service.enable(id), isA<AlreadyEnabled>());
      expect(await service.enable('test.state.nope'), isA<PluginUnknown>());
    });

    test('keeps sign-in: disabling and enabling delete nothing', () async {
      final id = await ready();
      final pin = await TrustStore(db, firstParty: firstParty).pinFor(id);
      expect(pin, isNotNull, reason: 'the signed install pinned the key');
      await db.customStatement(
        'INSERT INTO plugin_kv (plugin_id, key, value, size_bytes) '
        "VALUES ('$id', 'session', '\"tok\"', 5)",
      );
      await db.customStatement(
        'INSERT INTO plugin_cookies (plugin_id, domain, path, name, value, '
        'host_only, secure, http_only, same_site, session, expires_us, '
        "created_us, last_access_us, size_bytes) VALUES ('$id', "
        "'librivox.org', '/', 'sid', 'abc', 1, 1, 1, NULL, 0, 99, 1, 1, 10)",
      );
      final tables = ['plugin_kv', 'plugin_cookies', 'plugin_key_pins'];
      final before = {for (final t in tables) t: await rows(t)};
      final bundleBefore = File((await store.byId(id))!.bundleFile(layout).path)
          .readAsBytesSync();

      await service.disable(id);
      final during = {for (final t in tables) t: await rows(t)};
      await service.enable(id);
      final after = {for (final t in tables) t: await rows(t)};

      expect(during, before);
      expect(after, before);
      expect(
        (await store.byId(id))!.bundleFile(layout).readAsBytesSync(),
        bundleBefore,
      );
      expect(
        await TrustStore(db, firstParty: firstParty).pinFor(id),
        isNotNull,
      );
    });

    test('is refused for needs-update and damaged plugins, leaving the '
        'switch alone', () async {
      final newer = await install(api: '1.4'); // host supports 1.0
      final damaged = await install();
      File(damaged.bundleFile(layout).path).writeAsStringSync('// tampered');
      await service.reconcile();

      final r1 = await service.enable(newer.pluginId);
      expect(r1, isA<EnableRefused>());
      expect((r1 as EnableRefused).state, isA<PluginNeedsUpdate>());
      final r2 = await service.enable(damaged.pluginId);
      expect((r2 as EnableRefused).state, isA<PluginInstallDamaged>());
      expect(scheduler.pluginIds, isEmpty);
      expect(await enabledColumn(newer.pluginId), isTrue);
    });
  });

  group('needs update', () {
    test('a plugin that declares a newer API is not registered, is refused '
        'with its own reason and keeps its data', () async {
      final plugin = await install(api: '1.4');
      await db.customStatement(
        'INSERT INTO plugin_kv (plugin_id, key, value, size_bytes) '
        "VALUES ('${plugin.pluginId}', 'k', '1', 1)",
      );
      final report = await service.reconcile();

      final state = report[plugin.pluginId];
      expect(state, isA<PluginNeedsUpdate>());
      expect((state! as PluginNeedsUpdate).kind, NeedsUpdateKind.appTooOld);
      expect(
        (state as PluginNeedsUpdate).error.code,
        PackageErrorCode.packageApiTooNew,
      );
      expect(scheduler.pluginIds, isEmpty);

      final result = await search(plugin.pluginId, 'ok');
      expect(codeOf(result), GatewayErrorCode.disabled);
      expect(result.errorOrNull!.reason, 'needs-update');
      expect(await rows('plugin_kv'), hasLength(1));
      expect(await enabledColumn(plugin.pluginId), isTrue);
    });

    test('a retired API major needs a plugin update', () async {
      final plugin = await install(
        api: '1.0',
        host: const HostApiSupport(major: 1, minor: 0),
      );
      final s2 = newScheduler();
      extraSchedulers.add(s2);
      final nextApp = newService(
        s2,
        host: const HostApiSupport(major: 2, minor: 0),
      );
      final report = await nextApp.reconcile();
      final state = report[plugin.pluginId]! as PluginNeedsUpdate;
      expect(state.kind, NeedsUpdateKind.pluginTooOld);
      expect(state.error.code, PackageErrorCode.packageApiUnsupported);
      expect(s2.pluginIds, isEmpty);
      await nextApp.dispose();
    });

    test('becomes enabled again when the host supports the version', () async {
      final plugin = await install(api: '1.4');
      await service.reconcile();
      expect(service.stateOf(plugin.pluginId), isA<PluginNeedsUpdate>());

      final s2 = newScheduler();
      extraSchedulers.add(s2);
      final newerApp = newService(
        s2,
        host: const HostApiSupport(major: 1, minor: 4),
      );
      final report = await newerApp.reconcile();
      expect(report[plugin.pluginId], isA<PluginEnabled>());
      expect(s2.pluginIds, contains(plugin.pluginId));
      await newerApp.dispose();
    });

    test('becomes enabled when a compatible version is installed and '
        'refreshed', () async {
      const id = 'test.state.upd';
      await install(id: id, api: '1.4', version: '1.0.0');
      await service.reconcile();
      expect(service.stateOf(id), isA<PluginNeedsUpdate>());
      final changes = <PluginStateChange>[];
      final sub = service.changes.listen(changes.add);

      // The update path replaces the files and the row; simulated here by a
      // fresh install of the compatible version.
      await db.customStatement(
        'DELETE FROM plugin_installs WHERE plugin_id = ?',
        [id],
      );
      Directory('${layout.pluginsDir.path}/$id').deleteSync(recursive: true);
      await install(id: id, api: '1.0', version: '1.1.0');
      expect(await service.refresh(id), isA<PluginEnabled>());

      expect(scheduler.pluginIds, contains(id));
      expect(codeOf(await search(id, 'ok')), isNull);
      await _settleQuietly();
      expect(changes.last.status!.state, isA<PluginEnabled>());
      expect(changes.last.status!.version, '1.1.0');
      await sub.cancel();
    });

    test('preserves the user choice separately', () async {
      final plugin = await install(api: '1.4');
      await service.reconcile();
      final id = plugin.pluginId;
      expect(await service.disable(id), isA<Disabled>());

      // Still reported as needs-update (it takes precedence), but the
      // user's switch is off.
      expect(service.stateOf(id), isA<PluginNeedsUpdate>());
      expect(service.statusOf(id)!.userEnabled, isFalse);
      expect(await enabledColumn(id), isFalse);

      // A compatible app: the plugin stays off, as the user left it.
      final s2 = newScheduler();
      extraSchedulers.add(s2);
      final newerApp = newService(
        s2,
        host: const HostApiSupport(major: 1, minor: 4),
      );
      final report = await newerApp.reconcile();
      expect(report[id], isA<PluginDisabledByUser>());
      expect(s2.pluginIds, isEmpty);
      expect(await newerApp.enable(id), isA<Enabled>());
      expect(s2.pluginIds, contains(id));
      await newerApp.dispose();
    });
  });

  group('state model', () {
    test('precedence: damaged, then needs update, then the user switch, '
        'then enabled', () async {
      final both = await install(api: '1.4');
      final off = await install(api: '1.4');
      final plain = await install();
      await service.reconcile();
      await service.disable(off.pluginId);
      expect(service.stateOf(both.pluginId), isA<PluginNeedsUpdate>());
      expect(service.stateOf(off.pluginId), isA<PluginNeedsUpdate>());
      await service.disable(plain.pluginId);
      expect(service.stateOf(plain.pluginId), isA<PluginDisabledByUser>());

      // Damage wins over both.
      File(both.bundleFile(layout).path).writeAsStringSync('// tampered');
      File(plain.bundleFile(layout).path).writeAsStringSync('// tampered');
      await service.reconcile();
      expect(service.stateOf(both.pluginId), isA<PluginInstallDamaged>());
      expect(service.stateOf(plain.pluginId), isA<PluginInstallDamaged>());
      expect(service.stateOf(off.pluginId), isA<PluginNeedsUpdate>());
      final gw = service.plugin(plain.pluginId)!;
      expect(gw.enabled, isFalse);
      expect(gw.disabledReason, 'damaged');
    });

    test('an invalid record is damaged and refused', () async {
      final id = await ready();
      await db.customStatement(
        "UPDATE plugin_installs SET manifest_json = '{' WHERE plugin_id = ?",
        [id],
      );
      final report = await service.reconcile();
      expect(report[id], const PluginInstallDamaged('record-invalid'));
      expect(scheduler.pluginIds, isEmpty);
      final result = await search(id, 'ok');
      expect(codeOf(result), GatewayErrorCode.disabled);
      expect(result.errorOrNull!.reason, 'damaged');
      expect(service.statusOf(id)!.name, isNull);
    });

    test('reconcile registers enabled compatible plugins and skips the '
        'rest', () async {
      final ok = await install();
      final off = await install();
      final newer = await install(api: '1.4');
      final broken = await install();
      await store.setEnabled(off.pluginId, enabled: false);
      File(broken.bundleFile(layout).path).deleteSync();

      final report = await service.reconcile();

      expect(report[ok.pluginId], isA<PluginEnabled>());
      expect(report[off.pluginId], isA<PluginDisabledByUser>());
      expect(report[newer.pluginId], isA<PluginNeedsUpdate>());
      expect(report[broken.pluginId], const PluginInstallDamaged('missing'));
      expect(scheduler.pluginIds.toSet(), {ok.pluginId});
      expect(
        [for (final s in service.all()) s.pluginId],
        [
          for (final p in [ok, off, newer, broken]) p.pluginId,
        ]..sort(),
      );

      // Idempotent.
      expect(await service.reconcile(), report);
      expect(scheduler.pluginIds.toSet(), {ok.pluginId});
    });

    test('refresh forgets a plugin whose row is gone', () async {
      final id = await ready();
      await db.customStatement(
        'DELETE FROM plugin_installs WHERE plugin_id = ?',
        [id],
      );
      expect(await service.refresh(id), isNull);
      expect(service.stateOf(id), isNull);
      expect(service.plugin(id), isNull);
      expect(scheduler.pluginIds, isEmpty);
    });

    test('publishes every change, in order, with a snapshot', () async {
      final changes = <PluginStateChange>[];
      final sub = service.changes.listen(changes.add);
      final id = await ready();
      await service.disable(id);
      await service.enable(id);
      await _settleQuietly();
      expect(
        [for (final c in changes) c.status!.state],
        [
          isA<PluginEnabled>(),
          isA<PluginDisabledByUser>(),
          isA<PluginEnabled>(),
        ],
      );
      expect(changes.map((c) => c.pluginId).toSet(), {id});
      expect(changes.first.status!.version, '1.0.0');
      await sub.cancel();
    });
  });
}
