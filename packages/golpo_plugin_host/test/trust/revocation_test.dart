// Applying revocations to installed plugins (task 5.7 of add-plugin-runtime;
// design D9 "Revocation (v1)"; plugin-management spec, "Revocation"): real
// installer, remover, state service, scheduler and gateway over real QuickJS
// plugins, an in-memory database and temporary directories.
//
// Every key here is a TEST ONLY key (tools/plugin-fixtures labels).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel, unknownLabel;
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

const _endless = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(seconds: 120),
);

/// `ok` answers; `wait` makes two host requests in a row (the second proves
/// plugin code ran after the first).
const _source = '''
async function search(q, page) {
  if (q.text === 'wait') { await host.fetch('first'); await host.fetch('after'); }
  return { items: [{ id: 'a', title: 'T', authors: ['A'], availability: 'free' }] };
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

  @override
  void callStarted(int callId, String entryPoint) => started.add(entryPoint);

  @override
  void callEnded(int callId) {}
}

final class _LinkSource implements InstallSource {
  _LinkSource(this.bytes);
  final List<int> bytes;

  @override
  InstallSourceKind get kind => InstallSourceKind.url;

  @override
  String get origin => 'https://github.com/example/plugin';

  @override
  Stream<List<int>> open() => Stream.value(bytes);
}

/// One run of the host: everything a restart builds anew.
final class _Boot {
  _Boot({
    required this.scheduler,
    required this.service,
    required this.revocation,
    required this.enforcer,
    required this.gateway,
    required this.start,
  });

  final PluginScheduler scheduler;
  final PluginStateService service;
  final RevocationService revocation;
  final RevocationEnforcer enforcer;
  final PluginGateway gateway;
  final RevocationStart start;

  Future<void> dispose() async {
    await enforcer.dispose();
    await service.dispose();
    await scheduler.dispose();
    await revocation.close();
  }
}

Future<ConsentDecision> _accept(ConsentRequest _) async =>
    ConsentDecision.accept;

SemanticVersion _v(String text) => SemanticVersion.tryParse(text)!;

void main() {
  late TestSigningKey fp;
  late TestSigningKey pub;
  late TestSigningKey other;
  late FirstPartyKeys firstParty;

  late Directory tmp;
  late Directory root;
  late LibraryDatabase db;
  late _Held dispatcher;
  late Map<String, List<String>> started;
  late List<_Boot> boots;
  var n = 0;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    fp = await TestSigningKey.fromLabel(firstPartyLabel);
    pub = await TestSigningKey.fromLabel(pinnedLabel);
    other = await TestSigningKey.fromLabel(unknownLabel);
    firstParty = FirstPartyKeys.of([fp.key], productBuild: false);
  });

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('golpo-revocation-');
    root = Directory('${tmp.path}/root')..createSync();
    db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    dispatcher = _Held();
    started = {};
    boots = [];
  });

  tearDown(() async {
    for (final b in boots) {
      await b.dispose();
    }
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  Future<Uint8List> list(
    int sequence, {
    List<Map<String, Object?>> packages = const [],
    List<Map<String, Object?>> keys = const [],
    List<Map<String, Object?>> plugins = const [],
    TestSigningKey? by,
  }) => signRevocationList(
    RevocationList.body(
      sequence: sequence,
      packages: packages,
      keys: keys,
      plugins: plugins,
    ),
    by ?? fp,
  );

  PluginInstaller installer() => PluginInstaller(
    db: db,
    trustStore: TrustStore(db, firstParty: firstParty),
    root: root,
  );

  Future<List<int>> package(
    String id, {
    String version = '1.0.0',
    String source = _source,
    TestSigningKey? signer,
  }) async => buildZip(
    await signedPackageEntries(
      signer ?? pub,
      overrides: {
        'id': id,
        'apiVersion': '1.0',
        'version': version,
        'capabilities': ['search'],
      },
      bundle: utf8.encode(source),
    ),
  );

  Future<InstalledPlugin> install({
    String? id,
    String version = '1.0.0',
    String source = _source,
  }) async {
    final outcome = await installer().install(
      PackageBytesSource(
        await package(
          id ?? 'test.rev.p${n++}',
          version: version,
          source: '$source\n// ${n++}',
        ),
        name: 'p.golpo',
      ),
      consent: _accept,
    );
    expect(outcome, isA<Installed>(), reason: '$outcome');
    return (outcome as Installed).plugin;
  }

  PluginScheduler newScheduler() => PluginScheduler(
    observerFor: (id) => _Observer(started.putIfAbsent(id, () => [])),
    runtimeFactory: (bundle, observer) => PluginRuntime(
      bundle,
      limits: _endless,
      hostDispatcher: dispatcher,
      observer: observer,
      signInFlavour: SignInFlavour.open,
    ),
    signInFlavour: SignInFlavour.open,
  );

  /// A launch: the documented startup sequence over the same database and
  /// files. [shipped] is the shipped list's bytes (null: unreadable).
  Future<_Boot> boot(List<int>? shipped) async {
    final scheduler = newScheduler();
    final revocation = RevocationService(db, firstParty: firstParty);
    final policy = RevocationPolicy(
      service: revocation,
      locks: PluginLockStore(db),
    );
    final service = PluginStateService(
      store: InstalledPluginStore(db),
      layout: InstallLayout(root),
      scheduler: scheduler,
      revocation: policy,
    );
    final enforcer = RevocationEnforcer(revocation: revocation, state: service);
    final remover = PluginRemover(
      db: db,
      root: root,
      trustStore: TrustStore(db, firstParty: firstParty),
      scheduler: scheduler,
      wipes: const [],
    );
    final start = await startPluginHost(
      installer: installer(),
      remover: remover,
      enforcer: enforcer,
      shippedList: shipped,
    );
    final b = _Boot(
      scheduler: scheduler,
      service: service,
      revocation: revocation,
      enforcer: enforcer,
      gateway: PluginGateway(scheduler: scheduler, plugins: service),
      start: start,
    );
    boots.add(b);
    return b;
  }

  Future<void> shutdown(_Boot b) async {
    await b.dispose();
    boots.remove(b);
  }

  Future<GatewayResult<PluginSearchPage>> search(
    _Boot b,
    String id, [
    String text = 'ok',
  ]) => b.gateway.search(id, PluginSearchQuery(text: text));

  /// Loads a later list and waits until the plugins are re-evaluated.
  Future<void> ship(_Boot b, List<int> bytes) async {
    await b.revocation.load(bytes);
    await b.enforcer.settled;
  }

  PluginLock lockOf(_Boot b, String id) {
    final state = b.service.stateOf(id);
    expect(state, isA<PluginLocked>());
    return (state! as PluginLocked).lock;
  }

  void expectRefused(GatewayResult<PluginSearchPage> r, String reason) {
    expect(r, isA<GatewayFailure<PluginSearchPage>>());
    final failure = r as GatewayFailure<PluginSearchPage>;
    expect(failure.error.code, GatewayErrorCode.disabled);
    expect(failure.error.reason, reason);
  }

  group('applying the list', () {
    test('a revoked signer key locks the plugin with the reason', () async {
      final p = await install();
      final b = await boot(await list(1));
      expect(b.service.stateOf(p.pluginId), isA<PluginEnabled>());
      expect(
        await search(b, p.pluginId),
        isA<GatewaySuccess<PluginSearchPage>>(),
      );

      await ship(
        b,
        await list(
          2,
          keys: [
            {'keyId': pub.keyId, 'reason': 'publisher key compromised'},
          ],
        ),
      );
      final lock = lockOf(b, p.pluginId);
      expect(lock.scope, RevocationScope.key);
      expect(lock.subject, pub.keyId);
      expect(lock.reason, 'publisher key compromised');
      expect(lock.message, 'Disabled by Golpo: publisher key compromised');
      expect(b.scheduler.pluginIds, isNot(contains(p.pluginId)));
      expectRefused(await search(b, p.pluginId), 'revoked');
    });

    test('a revoked bundle hash locks the plugin', () async {
      final p = await install();
      final b = await boot(await list(1));
      await ship(
        b,
        await list(
          2,
          packages: [
            {'bundleSha256': p.bundleSha256, 'reason': 'malicious behaviour'},
          ],
        ),
      );
      final lock = lockOf(b, p.pluginId);
      expect(lock.scope, RevocationScope.package);
      expect(lock.subject, p.bundleSha256);
      expect(lock.reason, 'malicious behaviour');
    });

    test('a revoked plugin id locks every version of it', () async {
      final p = await install();
      final b = await boot(
        await list(
          1,
          plugins: [
            {'pluginId': p.pluginId, 'reason': 'removed by its author'},
          ],
        ),
      );
      final lock = lockOf(b, p.pluginId);
      expect(lock.scope, RevocationScope.plugin);
      expect(lock.reason, 'removed by its author');
      expect(lock.version, '1.0.0');
    });

    test('a revoked version locks that version only', () async {
      final a = await install(id: 'test.rev.versioned');
      final c = await install(id: 'test.rev.other');
      final b = await boot(
        await list(
          1,
          plugins: [
            {
              'pluginId': a.pluginId,
              'versions': ['1.0.0'],
              'reason': 'leaks tokens',
            },
            {
              'pluginId': c.pluginId,
              'versions': ['9.9.9'],
              'reason': 'not this version',
            },
          ],
        ),
      );
      expect(lockOf(b, a.pluginId).reason, 'leaks tokens');
      expect(b.service.stateOf(c.pluginId), isA<PluginEnabled>());
    });

    test('an unrelated plugin is unaffected and keeps running', () async {
      final bad = await install(id: 'test.rev.bad');
      final good = await install(id: 'test.rev.good');
      final b = await boot(
        await list(
          1,
          packages: [
            {'bundleSha256': bad.bundleSha256, 'reason': 'malicious'},
          ],
        ),
      );
      expect(b.service.stateOf(bad.pluginId), isA<PluginLocked>());
      expect(b.service.stateOf(good.pluginId), isA<PluginEnabled>());
      expect(
        await search(b, good.pluginId),
        isA<GatewaySuccess<PluginSearchPage>>(),
      );
      expect(started[bad.pluginId] ?? const <String>[], isEmpty);
    });

    test('the change stream publishes the lock with the reason', () async {
      final p = await install();
      final b = await boot(await list(1));
      final change = b.service.changes.firstWhere(
        (c) => c.status?.state is PluginLocked,
      );
      await ship(
        b,
        await list(
          2,
          keys: [
            {'keyId': pub.keyId, 'reason': 'publisher key compromised'},
          ],
        ),
      );
      final seen = await change;
      expect(seen.pluginId, p.pluginId);
      expect(
        (seen.status!.state as PluginLocked).message,
        'Disabled by Golpo: publisher key compromised',
      );
      expect(seen.status!.userEnabled, isTrue);
    });
  });

  group('a running plugin', () {
    test('is stopped when the list changes and runs nothing after', () async {
      final p = await install();
      final b = await boot(await list(1));
      final call = search(b, p.pluginId, 'wait');
      final first = await dispatcher.waitFor(p.pluginId);
      expect(first.pluginId, p.pluginId);

      await ship(
        b,
        await list(
          2,
          packages: [
            {'bundleSha256': p.bundleSha256, 'reason': 'malicious behaviour'},
          ],
        ),
      );
      // The call ended (with an error) and the runtime is gone.
      expect(await call, isA<GatewayFailure<PluginSearchPage>>());
      expect(b.scheduler.pluginIds, isNot(contains(p.pluginId)));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(
        dispatcher.of(p.pluginId),
        hasLength(1),
        reason: 'the second host request never happened',
      );
      expectRefused(await search(b, p.pluginId), 'revoked');
    });
  });

  group('startup', () {
    test('a revoked plugin never runs an entry point at launch', () async {
      final p = await install();
      final good = await install();
      final b = await boot(
        await list(
          1,
          packages: [
            {'bundleSha256': p.bundleSha256, 'reason': 'malicious behaviour'},
          ],
        ),
      );
      expect(b.start.states[p.pluginId], isA<PluginLocked>());
      expect(b.start.states[good.pluginId], isA<PluginEnabled>());
      expect(b.scheduler.pluginIds, {good.pluginId});
      expect(started[p.pluginId] ?? const <String>[], isEmpty);
      expect(b.start.load.snapshot.source, RevocationSource.shipped);
    });
  });

  group('persistence', () {
    test('the lock survives a restart with no list available', () async {
      final p = await install();
      final b = await boot(
        await list(
          1,
          keys: [
            {'keyId': pub.keyId, 'reason': 'publisher key compromised'},
          ],
        ),
      );
      expect(b.service.stateOf(p.pluginId), isA<PluginLocked>());
      await shutdown(b);

      // Offline restart with nothing shipped and not even a stored list:
      // only the persisted lock is left.
      await db.customStatement('DELETE FROM plugin_revocation_state');
      final again = await boot(null);
      expect(again.revocation.current.isAvailable, isFalse);
      final lock = lockOf(again, p.pluginId);
      expect(lock.reason, 'publisher key compromised');
      expect(again.scheduler.pluginIds, isEmpty);
      expect(started[p.pluginId] ?? const <String>[], isEmpty);
      expectRefused(await search(again, p.pluginId), 'revoked');
    });

    test('the lock survives a restart with a list that revokes nothing '
        '(it is not lifted silently)', () async {
      final p = await install();
      final b = await boot(
        await list(
          1,
          packages: [
            {'bundleSha256': p.bundleSha256, 'reason': 'malicious behaviour'},
          ],
        ),
      );
      expect(b.service.stateOf(p.pluginId), isA<PluginLocked>());
      await shutdown(b);

      final again = await boot(await list(2));
      expect(again.revocation.current.source, RevocationSource.shipped);
      expect(lockOf(again, p.pluginId).reason, 'malicious behaviour');
      expect(started[p.pluginId] ?? const <String>[], isEmpty);
    });

    test('a tampered shipped list keeps the last verified list', () async {
      final p = await install();
      final good = await install();
      final b = await boot(
        await list(
          1,
          packages: [
            {'bundleSha256': p.bundleSha256, 'reason': 'malicious behaviour'},
          ],
        ),
      );
      await shutdown(b);

      // The shipped file now claims to revoke nothing but was edited after
      // signing.
      final signed = await list(2);
      final json = jsonDecode(utf8.decode(signed)) as Map<String, Object?>;
      (json['list']! as Map<String, Object?>)['sequence'] = 3;
      final tampered = utf8.encode(jsonEncode(json));
      final again = await boot(tampered);
      expect(
        again.start.load.failures,
        contains(RevocationListFailure.badSignature),
      );
      expect(again.revocation.current.source, RevocationSource.lastGood);
      expect(again.start.states[p.pluginId], isA<PluginLocked>());
      expect(again.start.states[good.pluginId], isA<PluginEnabled>());
      expect(started[p.pluginId] ?? const <String>[], isEmpty);
    });

    test(
      'a list signed by an unknown key or rolled back does not unlock',
      () async {
        final p = await install();
        final b = await boot(
          await list(
            5,
            packages: [
              {'bundleSha256': p.bundleSha256, 'reason': 'malicious behaviour'},
            ],
          ),
        );
        await shutdown(b);

        final forged = await list(9, by: other);
        final rolledBack = await list(2);
        for (final shipped in [forged, rolledBack]) {
          final again = await boot(shipped);
          expect(again.start.load.failures, isNotEmpty);
          expect(again.start.states[p.pluginId], isA<PluginLocked>());
          expect(started[p.pluginId] ?? const <String>[], isEmpty);
          await shutdown(again);
        }
      },
    );
  });

  group('no verified list', () {
    test('blocks every plugin as unverified, not revoked, and not persisted; '
        'a verified list clears it', () async {
      final p = await install();
      final b = await boot(null);
      expect(b.start.load.failures, contains(RevocationListFailure.missing));
      expect(b.service.stateOf(p.pluginId), isA<PluginRevocationUnverified>());
      expect(b.service.stateOf(p.pluginId)!.canRun, isFalse);
      expect(b.scheduler.pluginIds, isEmpty);
      expectRefused(await search(b, p.pluginId), 'revocation-unverified');
      expect(started[p.pluginId] ?? const <String>[], isEmpty);
      expect(await b.service.enable(p.pluginId), isA<EnableRefused>());

      final columns = await db
          .customSelect('SELECT revoked_scope FROM plugin_installs')
          .get();
      expect(columns.single.data['revoked_scope'], isNull);

      // A transient failure: the next launch has a verified list.
      await shutdown(b);
      final again = await boot(await list(1));
      expect(again.service.stateOf(p.pluginId), isA<PluginEnabled>());
      expect(
        await search(again, p.pluginId),
        isA<GatewaySuccess<PluginSearchPage>>(),
      );
    });

    test('recovers in the same run when a list verifies later', () async {
      final p = await install();
      final b = await boot(null);
      expect(b.service.stateOf(p.pluginId), isA<PluginRevocationUnverified>());
      await ship(b, await list(1));
      expect(b.service.stateOf(p.pluginId), isA<PluginEnabled>());
      expect(
        await search(b, p.pluginId),
        isA<GatewaySuccess<PluginSearchPage>>(),
      );
    });
  });

  group('the locked plugin', () {
    test('cannot be enabled and keeps the user\'s switch; is not lifted by a '
        'later list', () async {
      final p = await install();
      final b = await boot(
        await list(
          1,
          packages: [
            {'bundleSha256': p.bundleSha256, 'reason': 'malicious behaviour'},
          ],
        ),
      );
      final outcome = await b.service.enable(p.pluginId);
      expect(outcome, isA<EnableRefused>());
      expect((outcome as EnableRefused).state, isA<PluginLocked>());
      final status = b.service.statusOf(p.pluginId)!;
      expect(status.userEnabled, isTrue);
      expect(status.state, isA<PluginLocked>());

      // A later list that no longer names it does not unlock it.
      await ship(b, await list(2));
      expect(b.service.stateOf(p.pluginId), isA<PluginLocked>());
      expect(await b.service.enable(p.pluginId), isA<EnableRefused>());
      expect(b.scheduler.pluginIds, isEmpty);
    });

    test('a plugin the user switched off is locked too, and keeps its '
        'switch', () async {
      final p = await install();
      final b = await boot(await list(1));
      await b.service.disable(p.pluginId);
      await ship(
        b,
        await list(
          2,
          plugins: [
            {'pluginId': p.pluginId, 'reason': 'removed by its author'},
          ],
        ),
      );
      expect(b.service.stateOf(p.pluginId), isA<PluginLocked>());
      expect(b.service.statusOf(p.pluginId)!.userEnabled, isFalse);
    });

    test('keeps its data', () async {
      final p = await install();
      await db.customStatement(
        'INSERT INTO plugin_kv (plugin_id, key, value, size_bytes) '
        "VALUES ('${p.pluginId}', 'k', 'v', 2)",
      );
      final b = await boot(
        await list(
          1,
          packages: [
            {'bundleSha256': p.bundleSha256, 'reason': 'malicious behaviour'},
          ],
        ),
      );
      expect(b.service.stateOf(p.pluginId), isA<PluginLocked>());
      final rows = await db.customSelect('SELECT * FROM plugin_kv').get();
      expect(rows, hasLength(1));
    });

    test(
      'an update to a bundle that is not revoked clears a package lock',
      () async {
        final p = await install(id: 'test.rev.updated');
        final b = await boot(
          await list(
            1,
            packages: [
              {'bundleSha256': p.bundleSha256, 'reason': 'malicious behaviour'},
            ],
          ),
        );
        expect(b.service.stateOf(p.pluginId), isA<PluginLocked>());

        final updater = PluginUpdater(
          db: db,
          trustStore: TrustStore(
            db,
            firstParty: firstParty,
            isRevoked: b.revocation.isKeyRevoked,
          ),
          root: root,
          isPackageRevoked: b.revocation.isPackageRevoked,
        );
        final outcome = await updater.update(
          p.pluginId,
          _LinkSource(
            await package(
              p.pluginId,
              version: '1.1.0',
              source: '$_source\n// fixed',
            ),
          ),
          consent: _accept,
          trigger: UpdateTrigger.updateCheck,
        );
        expect(outcome, isA<Updated>(), reason: '$outcome');
        expect(await b.service.refresh(p.pluginId), isA<PluginEnabled>());
        expect(
          await search(b, p.pluginId),
          isA<GatewaySuccess<PluginSearchPage>>(),
        );
        final columns = await db
            .customSelect('SELECT revoked_scope FROM plugin_installs')
            .get();
        expect(columns.single.data['revoked_scope'], isNull);
      },
    );

    test('an update from a revoked key is refused and a key lock is not '
        'cleared by a new bundle of the same signer', () async {
      final p = await install(id: 'test.rev.keylock');
      final b = await boot(
        await list(
          1,
          keys: [
            {'keyId': pub.keyId, 'reason': 'publisher key compromised'},
          ],
        ),
      );
      expect(lockOf(b, p.pluginId).scope, RevocationScope.key);
      final updater = PluginUpdater(
        db: db,
        trustStore: TrustStore(
          db,
          firstParty: firstParty,
          isRevoked: b.revocation.isKeyRevoked,
        ),
        root: root,
        isPackageRevoked: b.revocation.isPackageRevoked,
      );
      final outcome = await updater.update(
        p.pluginId,
        _LinkSource(await package(p.pluginId, version: '1.1.0')),
        consent: _accept,
        trigger: UpdateTrigger.updateCheck,
      );
      expect(outcome, isNot(isA<Updated>()));
      await b.service.refresh(p.pluginId);
      expect(b.service.stateOf(p.pluginId), isA<PluginLocked>());

      // The lock holds once the list is gone.
      await db.customStatement('DELETE FROM plugin_revocation_state');
      await shutdown(b);
      final again = await boot(null);
      expect(again.service.stateOf(p.pluginId), isA<PluginLocked>());
    });

    test('can be removed, which deletes the lock with the rest', () async {
      final p = await install();
      final b = await boot(
        await list(
          1,
          packages: [
            {'bundleSha256': p.bundleSha256, 'reason': 'malicious behaviour'},
          ],
        ),
      );
      final remover = PluginRemover(
        db: db,
        root: root,
        trustStore: TrustStore(db, firstParty: firstParty),
        scheduler: b.scheduler,
        wipes: const [],
      );
      expect(await remover.remove(p.pluginId), isA<Removed>());
      expect(await b.service.refresh(p.pluginId), isNull);
      expect(
        await db.customSelect('SELECT * FROM plugin_installs').get(),
        isEmpty,
      );
      expect(started[p.pluginId] ?? const <String>[], isEmpty);

      // A fresh install of the same id (another bundle) is judged afresh:
      // nothing of the old lock is left.
      final again = await install(id: p.pluginId);
      expect(again.bundleSha256, isNot(p.bundleSha256));
      expect(await b.service.refresh(p.pluginId), isA<PluginEnabled>());
    });
  });

  group('policy', () {
    test('a lock whose columns cannot be read stays locked', () async {
      final p = await install();
      await db.customStatement(
        "UPDATE plugin_installs SET revoked_scope = 'bogus'",
      );
      final b = await boot(await list(1));
      expect(lockOf(b, p.pluginId).scope, RevocationScope.unreadable);
    });

    test(
      'checks the version with the list order key, bundle, plugin',
      () async {
        final p = await install();
        final b = await boot(
          await list(
            1,
            keys: [
              {'keyId': pub.keyId, 'reason': 'key reason'},
            ],
            packages: [
              {'bundleSha256': p.bundleSha256, 'reason': 'package reason'},
            ],
            plugins: [
              {
                'pluginId': p.pluginId,
                'versions': [_v('1.0.0').toString()],
                'reason': 'plugin reason',
              },
            ],
          ),
        );
        expect(lockOf(b, p.pluginId).reason, 'key reason');
      },
    );
  });

  group('migration', () {
    test('version 7 with data becomes version $pluginRevocationLocksVersion '
        'and keeps the data', () async {
      final fresh = LibraryDatabase(NativeDatabase.memory());
      addTearDown(fresh.close);
      final steps = pluginLibraryFeature().steps;
      final index = steps.indexWhere(
        (s) => s.name == pluginRevocationLocksStepName,
      );
      expect(pluginRevocationLocksVersion, 8);
      expect(steps[index].toVersion, 8);
      expect(steps[index - 1].toVersion, 7);
      expect(steps[index + 1].name, pluginCreditLedgerStepName);
      for (final step in steps.take(index)) {
        await step.apply(_Ctx(fresh));
      }
      await fresh.customStatement(
        'INSERT INTO plugin_installs (plugin_id, version, trust, key_id, '
        'source_kind, source_value, installed_at_us, enabled, manifest_json, '
        'manifest_sha256, bundle_file, bundle_sha256) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'p',
          '1.0.0',
          'unverified',
          null,
          'file',
          '',
          0,
          1,
          '{}',
          '0' * 64,
          'plugin.js',
          '1' * 64,
        ],
      );
      await fresh.customStatement(
        'INSERT INTO plugin_logs (plugin_id, time_us, level, message, '
        "from_host, size_bytes) VALUES ('p', 1, 'info', 'hello', 0, 70)",
      );
      await steps[index].apply(_Ctx(fresh));
      final rows = await fresh
          .customSelect('SELECT * FROM plugin_installs')
          .get();
      expect(rows, hasLength(1));
      expect(rows.single.data['bundle_sha256'], '1' * 64);
      expect(rows.single.data['revoked_scope'], isNull);
      expect(
        await fresh.customSelect('SELECT * FROM plugin_logs').get(),
        hasLength(1),
      );

      final locks = PluginLockStore(fresh);
      expect(await locks.read('p'), isNull);
      final lock = PluginLock(
        pluginId: 'p',
        scope: RevocationScope.package,
        subject: '1' * 64,
        reason: 'malicious behaviour',
      );
      await locks.write(lock, at: DateTime.utc(2026));
      expect(await locks.read('p'), lock);
      await locks.clear('p');
      expect(await locks.read('p'), isNull);
    });
  });
}
