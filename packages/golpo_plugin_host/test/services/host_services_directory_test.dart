/// The per-plugin host services directory (task 8.3 of add-plugin-runtime;
/// design W7). Hermetic: DNS is a fake and every connection goes to a
/// loopback TLS server with TEST ONLY certificates
/// (`test/support/https_harness.dart`); cookies live in a real in-memory
/// library database. Waits are on events, never on fixed sleeps.
library;

import 'dart:async';

import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';

const _a = 'org.example.alpha';
const _b = 'org.example.beta';

Matcher _rejects(String code, String reason) => throwsA(
  isA<HostCallError>()
      .having((e) => e.code, 'code', code)
      .having((e) => e.reason, 'reason', reason),
);

PluginManifest _manifest(String id, List<String> network, String version) {
  final parsed = parseManifestJson({
    'id': id,
    'name': id,
    'version': version,
    'author': {'name': 'Test'},
    'description': 'TEST ONLY',
    'apiVersion': '1.0',
    'capabilities': ['search'],
    'permissions': {'network': network, 'secureStorage': false},
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  if (parsed is! ManifestParsed) {
    fail('bad test manifest: ${(parsed as ManifestRejected).errors}');
  }
  return parsed.manifest;
}

InstalledPlugin _record(
  String id,
  List<String> network, {
  String version = '1.0.0',
  bool enabled = true,
}) => InstalledPlugin(
  pluginId: id,
  version: version,
  trust: TrustLevel.unverified,
  signerKeyId: null,
  sourceKind: InstallSourceKind.file,
  sourceValue: 'p.golpo',
  installedAt: DateTime.utc(2026),
  enabled: enabled,
  manifest: _manifest(id, network, version),
  canonicalManifest: '{}',
  manifestSha256: 'a' * 64,
  bundleSha256: 'b' * 64,
  iconSha256: null,
);

/// Runs the plugin feature's migration steps on a plain database.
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

/// The shared services: records what reaches them and can hold a request.
final class _Shared implements HostDispatcher {
  final seen = <HostRequest>[];
  Completer<Object?>? hold;

  @override
  Future<Object?> dispatch(HostRequest request) async {
    seen.add(request);
    final h = hold;
    if (h != null) return h.future;
    return {'plugin': request.pluginId, 'member': request.member};
  }
}

Future<void> _until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!done()) {
    if (DateTime.now().isAfter(end)) throw StateError('condition not reached');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late HttpsHarness h;
  late LibraryDatabase db;
  late PluginCookieStore cookies;
  late GatewayPluginTable table;
  late StreamController<PluginStateChange> changes;
  late _Shared shared;
  late Map<String, InstalledPlugin> records;
  late List<String> lookups;
  late List<List<String>> clients;
  Completer<void>? lookupGate;
  late HostServicesDirectory dir;
  var requestId = 0;

  void install(InstalledPlugin record) {
    records[record.pluginId] = record;
    table.put(
      GatewayPlugin.fromManifest(record.manifest, enabled: record.enabled),
    );
  }

  setUp(() async {
    h = await HttpsHarness.start();
    addTearDown(h.close);
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    addTearDown(db.close);
    cookies = PluginCookieStore(db);
    table = GatewayPluginTable();
    changes = StreamController<PluginStateChange>.broadcast();
    addTearDown(changes.close);
    shared = _Shared();
    records = {};
    lookups = [];
    clients = [];
    lookupGate = null;
    dir = HostServicesDirectory(
      plugins: table,
      records: (id) async {
        lookups.add(id);
        final record = records[id]; // what the row says when it is read
        final gate = lookupGate;
        if (gate != null) await gate.future;
        return record;
      },
      changes: changes.stream,
      shared: shared,
      appVersion: '1.2.3',
      cookies: cookies,
      clientFor: (allowlist) {
        clients.add(allowlist.patterns);
        return h.client(allowlist.patterns);
      },
    );
    addTearDown(dir.dispose);
    install(_record(_a, ['api.example.org', 'example.org']));
    install(_record(_b, ['cdn.example.org', 'example.org']));
    h
      ..ok('https://api.example.org/a', 'api')
      ..ok('https://cdn.example.org/b', 'cdn');
  });

  HostRequest request(
    String plugin,
    String member,
    List<Object?> args, [
    HostCallCancellation? cancellation,
  ]) => HostRequest(
    pluginId: plugin,
    callId: 1,
    entryPoint: 'search',
    requestId: requestId++,
    member: member,
    args: List.unmodifiable(args),
    cancellation: cancellation ?? HostCallCancellation(),
  );

  Future<Map<String, Object?>> fetch(String plugin, String url) async =>
      (await dir.dispatch(request(plugin, 'fetch', [url])))!
          as Map<String, Object?>;

  void announce(String id, PluginState? state, {String version = '1.0.0'}) =>
      changes.add(
        PluginStateChange(
          id,
          state == null
              ? null
              : PluginStatus(
                  pluginId: id,
                  state: state,
                  userEnabled: state is PluginEnabled,
                  version: version,
                ),
        ),
      );

  group('allowlists do not cross', () {
    test('plugin A cannot fetch a domain only plugin B declared', () async {
      await expectLater(
        fetch(_a, 'https://cdn.example.org/b'),
        _rejects('network', 'domain-not-allowed'),
      );
      expect(h.requestsTo('cdn.example.org'), isEmpty);
      expect((await fetch(_b, 'https://cdn.example.org/b'))['body'], 'cdn');
      await expectLater(
        fetch(_b, 'https://api.example.org/a'),
        _rejects('network', 'domain-not-allowed'),
      );
      expect((await fetch(_a, 'https://api.example.org/a'))['body'], 'api');
      expect(h.requestsTo('api.example.org'), hasLength(1));
    });

    test('each plugin gets a client over its own record only', () async {
      await fetch(_a, 'https://api.example.org/a');
      await fetch(_b, 'https://cdn.example.org/b');
      expect(clients, [
        ['api.example.org', 'example.org'],
        ['cdn.example.org', 'example.org'],
      ]);
      expect(lookups, [_a, _b]);
    });

    test('an id in the arguments selects nothing; shared members get the '
        'verified id', () async {
      await expectLater(
        dir.dispatch(
          request(_a, 'fetch', [
            'https://cdn.example.org/b',
            {
              'headers': {'x-plugin': _b},
            },
          ]),
        ),
        _rejects('network', 'domain-not-allowed'),
      );
      final r = request(_a, 'storage.get', [_b]);
      expect(await dir.dispatch(r), {'plugin': _a, 'member': 'storage.get'});
      expect(shared.seen.single, same(r));
      expect(lookups, [_a], reason: 'only the caller was looked up');
    });

    test('fetch never reaches the shared services', () async {
      await fetch(_a, 'https://api.example.org/a');
      expect(shared.seen, isEmpty);
    });
  });

  group('cookies do not cross', () {
    test('a cookie set for plugin A on a shared domain is never sent for '
        'plugin B', () async {
      h
        ..on('https://example.org/login', (r) {
          r.response.headers.add('set-cookie', 'sid=alpha-secret; Path=/');
          return r.response.close();
        })
        ..ok('https://example.org/me', 'me');
      await fetch(_a, 'https://example.org/login');
      await fetch(_b, 'https://example.org/me');
      await fetch(_a, 'https://example.org/me');
      final me = h.requestsTo('example.org').where((r) => r.path == '/me');
      expect(me.first.header('cookie'), isNull, reason: 'B sent no cookie');
      expect(me.last.header('cookie'), 'sid=alpha-secret');
      expect(await cookies.jarFor(_b).count(), 0);
      expect(await cookies.jarFor(_a).count(), 1);
    });
  });

  group('one service per plugin', () {
    test('concurrent first use builds one service, not two', () async {
      final gate = lookupGate = Completer<void>();
      final calls = [
        for (var i = 0; i < 6; i++) fetch(_a, 'https://api.example.org/a'),
      ];
      await _until(() => lookups.isNotEmpty);
      await pumpEventQueue();
      gate.complete();
      final results = await Future.wait(calls);
      expect(results.map((r) => r['body']), everyElement('api'));
      expect(lookups, [_a]);
      expect(clients, hasLength(1));
      await fetch(_a, 'https://api.example.org/a');
      expect(clients, hasLength(1), reason: 'later calls reuse it');
    });

    test('a plugin that is not installed is refused before anything is '
        'built or forwarded', () async {
      await expectLater(
        fetch('org.example.ghost', 'https://api.example.org/a'),
        _rejects('plugin-fault', notInstalledReason),
      );
      await expectLater(
        dir.dispatch(request('org.example.ghost', 'storage.get', ['k'])),
        _rejects('plugin-fault', notInstalledReason),
      );
      expect(lookups, isEmpty);
      expect(clients, isEmpty);
      expect(shared.seen, isEmpty);
    });

    test('a directory entry without an install record is refused', () async {
      records.remove(_a);
      await expectLater(
        fetch(_a, 'https://api.example.org/a'),
        _rejects('plugin-fault', notInstalledReason),
      );
      expect(clients, isEmpty);
      install(_record(_a, ['api.example.org']));
      expect((await fetch(_a, 'https://api.example.org/a'))['body'], 'api');
    });

    test('a record switched off is refused even if the directory lags', () {
      records[_a] = _record(_a, ['api.example.org'], enabled: false);
      expect(
        fetch(_a, 'https://api.example.org/a'),
        _rejects('plugin-fault', disabledReason),
      );
    });
  });

  group('updates rebuild', () {
    test('an update that changes the allowlist: the old one is gone, the '
        'new one applies', () async {
      expect((await fetch(_a, 'https://api.example.org/a'))['body'], 'api');
      install(_record(_a, ['cdn.example.org'], version: '2.0.0'));
      announce(_a, const PluginEnabled(), version: '2.0.0');
      await pumpEventQueue();
      expect(dir.hasServices(_a), isFalse);
      await expectLater(
        fetch(_a, 'https://api.example.org/a'),
        _rejects('network', 'domain-not-allowed'),
      );
      expect((await fetch(_a, 'https://cdn.example.org/b'))['body'], 'cdn');
      expect(clients, [
        ['api.example.org', 'example.org'],
        ['cdn.example.org'],
      ]);
      expect(h.requestsTo('api.example.org'), hasLength(1));
    });

    test(
      'a fetch in flight on the old allowlist is aborted by the update',
      () async {
        final release = Completer<void>();
        h.on('https://api.example.org/slow', (r) async {
          await release.future;
          r.response.write('late');
          await r.response.close();
        });
        addTearDown(() {
          if (!release.isCompleted) release.complete();
        });
        final inFlight = fetch(_a, 'https://api.example.org/slow');
        await _until(() => h.requestsTo('api.example.org').isNotEmpty);
        install(_record(_a, ['cdn.example.org'], version: '2.0.0'));
        announce(_a, const PluginEnabled(), version: '2.0.0');
        await expectLater(inFlight, _rejects('network', 'aborted'));
      },
    );

    test('an update during the first build is never served from the stale '
        'record', () async {
      final gate = lookupGate = Completer<void>();
      final call = fetch(_a, 'https://cdn.example.org/b');
      await _until(() => lookups.isNotEmpty); // reading the old row
      install(_record(_a, ['cdn.example.org'], version: '2.0.0'));
      announce(_a, const PluginEnabled(), version: '2.0.0');
      await pumpEventQueue();
      lookupGate = null;
      gate.complete();
      expect((await call)['body'], 'cdn');
      expect(lookups, [_a, _a]);
      expect(clients, [
        ['cdn.example.org'],
      ]);
    });
  });

  group('disable and removal', () {
    Future<Future<Object?>> holdFetch() async {
      final release = Completer<void>();
      h.on('https://api.example.org/slow', (r) async {
        await release.future;
        r.response.write('late');
        await r.response.close();
      });
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      final inFlight = fetch(_a, 'https://api.example.org/slow');
      await _until(() => h.requestsTo('api.example.org').isNotEmpty);
      return inFlight;
    }

    test("a disabled plugin's in-flight and later requests fail as "
        'disabled', () async {
      final inFlightFetch = await holdFetch();
      shared.hold = Completer<Object?>();
      final inFlightShared = dir.dispatch(request(_a, 'storage.get', ['k']));
      await _until(() => shared.seen.isNotEmpty);
      table.put(
        GatewayPlugin.fromManifest(records[_a]!.manifest, enabled: false),
      );
      announce(_a, const PluginDisabledByUser());
      await expectLater(
        inFlightFetch,
        _rejects('plugin-fault', disabledReason),
      );
      await expectLater(
        inFlightShared,
        _rejects('plugin-fault', disabledReason),
      );
      shared.hold!.complete('too late');
      expect(dir.hasServices(_a), isFalse);
      await expectLater(
        fetch(_a, 'https://api.example.org/a'),
        _rejects('plugin-fault', disabledReason),
      );
      await expectLater(
        dir.dispatch(request(_a, 'storage.get', ['k'])),
        _rejects('plugin-fault', disabledReason),
      );
      expect(shared.seen, hasLength(1));
      // B is untouched.
      expect((await fetch(_b, 'https://cdn.example.org/b'))['body'], 'cdn');
    });

    test('a request is refused from the instant the directory says '
        'disabled, before any change is published', () async {
      await fetch(_a, 'https://api.example.org/a');
      table.put(
        GatewayPlugin.fromManifest(records[_a]!.manifest, enabled: false),
      );
      await expectLater(
        fetch(_a, 'https://api.example.org/a'),
        _rejects('plugin-fault', disabledReason),
      );
    });

    test("a removed plugin's in-flight and later requests fail as not "
        'installed (remover unpublish)', () async {
      final inFlight = await holdFetch();
      records.remove(_a); // the row goes first
      dir.forget(_a);
      await expectLater(inFlight, _rejects('plugin-fault', notInstalledReason));
      await expectLater(
        fetch(_a, 'https://api.example.org/a'),
        _rejects('plugin-fault', notInstalledReason),
      );
      // The state service has not caught up yet: still refused.
      await expectLater(
        dir.dispatch(request(_a, 'storage.get', ['k'])),
        _rejects('plugin-fault', notInstalledReason),
      );
      table.remove(_a);
      announce(_a, null);
      await pumpEventQueue();
      await expectLater(
        dir.dispatch(request(_a, 'storage.get', ['k'])),
        _rejects('plugin-fault', notInstalledReason),
      );
      expect(shared.seen, isEmpty);
    });

    test('a plugin installed again after a removal is served afresh', () async {
      await fetch(_a, 'https://api.example.org/a');
      records.remove(_a);
      dir.forget(_a);
      install(_record(_a, ['cdn.example.org']));
      await expectLater(
        fetch(_a, 'https://cdn.example.org/b'),
        _rejects('plugin-fault', notInstalledReason),
        reason: 'refused until the state service publishes it',
      );
      announce(_a, const PluginEnabled());
      await pumpEventQueue();
      expect((await fetch(_a, 'https://cdn.example.org/b'))['body'], 'cdn');
      expect(clients.last, ['cdn.example.org']);
    });

    test('a removal published by the state service fails requests in '
        'flight', () async {
      final inFlight = await holdFetch();
      records.remove(_a);
      table.remove(_a);
      announce(_a, null);
      await expectLater(inFlight, _rejects('plugin-fault', notInstalledReason));
    });

    test('re-enabling builds afresh', () async {
      await fetch(_a, 'https://api.example.org/a');
      table.put(
        GatewayPlugin.fromManifest(records[_a]!.manifest, enabled: false),
      );
      announce(_a, const PluginDisabledByUser());
      await pumpEventQueue();
      install(records[_a]!);
      announce(_a, const PluginEnabled());
      await pumpEventQueue();
      expect((await fetch(_a, 'https://api.example.org/a'))['body'], 'api');
      expect(clients, hasLength(2));
    });

    test(
      'dispose fails what is in flight and refuses later requests',
      () async {
        final inFlight = await holdFetch();
        final failed = expectLater(
          inFlight,
          _rejects('plugin-fault', directoryClosedReason),
        );
        await dir.dispose();
        await failed;
        await expectLater(
          fetch(_b, 'https://cdn.example.org/b'),
          _rejects('plugin-fault', directoryClosedReason),
        );
      },
    );
  });
}
