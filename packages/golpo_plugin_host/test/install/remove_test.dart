// Plugin removal (task 5.9 of add-plugin-runtime): bounded sign-out, then a
// wipe of every per-plugin store, with downloaded books kept. Real QuickJS
// plugins through the real scheduler, gateway and account service; real
// services on an in-memory database; the fake secure store; temp directories.
//
// Every key here is a TEST ONLY key (tools/plugin-fixtures labels).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart' show firstPartyLabel;
import 'package:test/test.dart';

import '../support/install_residue.dart';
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

/// The simulated process death of a crash-injection test.
final class _Crash implements Exception {}

const _token = 'tok-SECRET-value-0123456789';
const _cookie = 'COOKIE-SECRET-value-0123456789';

/// An account plugin. [signOut] is `ok`, `network`, `throw`, `hang` (never
/// resolves: the runtime faults it), `slow` (busy for 1.5 s) or `missing`;
/// [getAccount] is `ok` or `slow`.
String _js({String signOut = 'ok', String getAccount = 'ok'}) =>
    '''
function spin(ms) { var t = Date.now(); while (Date.now() - t < ms) {} }
async function getAccount() {
  ${getAccount == 'slow' ? 'spin(1500);' : ''}
  return { signedIn: true, displayName: 'Ann', ownedCount: 1 };
}
async function signIn() { return undefined; }
async function acquire() { return { status: 'owned' }; }
${switch (signOut) {
      'ok' => 'async function signOut() { return null; }',
      'network' => "async function signOut() { throw host.PluginError('network', 'offline'); }",
      'throw' => "async function signOut() { throw 'oops'; }",
      'hang' => 'async function signOut() { return new Promise(function () {}); }',
      'slow' => 'async function signOut() { spin(1500); return null; }',
      _ => '',
    }}
''';

Map<String, Object?> _overrides(String id) => {
  'id': id,
  'capabilities': ['account'],
  'permissions': {
    'network': ['*.mockstore.test'],
    'signIn': ['login.mockstore.test'],
    'secureStorage': true,
  },
};

/// The one setting every plugin of these tests declares.
List<SettingField>? _declared(String pluginId) => [
  SettingField(
    key: 'quality',
    label: 'Quality',
    type: SettingType.enumeration,
    defaultValue: 'high',
    options: const [
      SettingOption(value: 'high', label: 'High'),
      SettingOption(value: 'low', label: 'Low'),
    ],
  ),
];

/// One persistent world: what survives an app restart.
final class _World {
  _World._(
    this.tmp,
    this.root,
    this.db,
    this.keychain,
    this.settings,
    this.sync,
  );

  static Future<_World> create() async {
    final tmp = Directory.systemTemp.createTempSync('golpo-remove-');
    final root = Directory('${tmp.path}/root')..createSync();
    final db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    return _World._(
      tmp,
      root,
      db,
      InMemorySecureKeyValueStore(),
      LibraryPluginSettingsStore(db, declarations: _declared),
      InMemoryProgressSyncState(),
    );
  }

  final Directory tmp;
  final Directory root;
  final LibraryDatabase db;
  final InMemorySecureKeyValueStore keychain;
  final LibraryPluginSettingsStore settings;
  final InMemoryProgressSyncState sync;

  Future<void> close() async {
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  }
}

/// One process of the app on a [_World]: restart = a new [_Process].
final class _Process {
  _Process(
    this.world,
    this.firstParty, {
    Duration signOutBound = const Duration(milliseconds: 400),
    RemoveStageObserver? onStage,
    List<RemovalWipe> Function(List<RemovalWipe> standard)? wrapWipes,
  }) : secrets = InMemorySecretRegistry() {
    suspensionStore = LibrarySuspensionStore(world.db);
    accountCache = LibraryPluginAccountCache(world.db);
    scheduler = PluginScheduler(
      store: suspensionStore,
      signInFlavour: SignInFlavour.open,
    );
    table = GatewayPluginTable();
    gateway = PluginGateway(scheduler: scheduler, plugins: table);
    secure = PluginSecureStorageService(
      store: world.keychain,
      secrets: secrets,
    );
    storage = PluginStorageService(world.db);
    cookies = PluginCookieStore(world.db, secrets: secrets);
    logs = PluginLogStore(world.db, secrets: secrets);
    trust = TrustStore(world.db, firstParty: firstParty);
    installer = PluginInstaller(
      db: world.db,
      trustStore: trust,
      root: world.root,
    );
    accounts = PluginAccountService(
      gateway: gateway,
      cache: accountCache,
      wipers: [
        PluginSessionWiper('secure-storage', secure.clear),
        PluginSessionWiper('cookies', (id) async {
          await cookies.deleteForPlugin(id);
        }),
      ],
    );
    creditStore = LibraryCreditLedgerStore(world.db);
    credits = CreditLedger(suspender: scheduler.suspend, store: creditStore);
    final standard = standardWipes(
      secureStorage: secure,
      storage: storage,
      cookies: cookies,
      settings: world.settings,
      logs: logs,
      progressSync: world.sync,
      secrets: secrets,
      credits: credits,
      suspensions: suspensionStore,
      bookMetadata: LibraryBookMetadataStore(world.db),
    );
    remover = PluginRemover(
      db: world.db,
      root: world.root,
      trustStore: trust,
      scheduler: scheduler,
      wipes: wrapWipes == null ? standard : wrapWipes(standard),
      accounts: accounts,
      unpublish: table.remove,
      signOutBound: signOutBound,
      onStage: onStage,
    );
  }

  final _World world;
  final FirstPartyKeys firstParty;
  final InMemorySecretRegistry secrets;
  late final PluginScheduler scheduler;
  late final GatewayPluginTable table;
  late final PluginGateway gateway;
  late final PluginSecureStorageService secure;
  late final PluginStorageService storage;
  late final PluginCookieStore cookies;
  late final PluginLogStore logs;
  late final TrustStore trust;
  late final PluginInstaller installer;
  late final PluginAccountService accounts;
  late final LibraryCreditLedgerStore creditStore;
  late final CreditLedger credits;
  late final LibrarySuspensionStore suspensionStore;
  late final LibraryPluginAccountCache accountCache;
  late final PluginRemover remover;

  InstalledPluginStore get installed => installer.installed;

  /// Installs [id] (signed by [signer]) and registers it with the runtime.
  Future<InstalledPlugin> install(
    String id,
    TestSigningKey signer, {
    String? js,
    bool register = true,
    InstallSource? source,
    ConsentHook? consent,
  }) async {
    final bytes = buildZip(
      await signedPackageEntries(
        signer,
        bundle: utf8.encode(js ?? _js()),
        overrides: _overrides(id),
      ),
    );
    final outcome = await installer.install(
      source ?? PackageBytesSource(bytes, name: '$id.golpo'),
      consent: consent ?? (_) async => ConsentDecision.accept,
    );
    expect(outcome, isA<Installed>(), reason: '$outcome');
    final plugin = (outcome as Installed).plugin;
    if (register) {
      await scheduler.register(plugin.toBundle(installer.layout));
      table.put(plugin.toGatewayPlugin());
    }
    return plugin;
  }

  /// Writes something of [id] into every per-plugin store.
  Future<void> seed(String id) async {
    await storage.set(id, 'k', 'value-of-$id');
    await secure.set(id, 'token', '$_token-$id');
    await cookies.jarFor(id).setFromSignIn(
      Uri.parse('https://login.mockstore.test/'),
      [
        CapturedCookie(
          name: 'sid',
          value: '$_cookie-$id',
          expires: DateTime.now().toUtc().add(const Duration(days: 30)),
          secure: true,
        ),
      ],
    );
    await cookies.jarFor(id).flush();
    await world.settings.set(id, 'quality', 'high');
    await world.sync.save(id, const ProgressSyncRecord(deferred: true));
    await credits.observe(
      id,
      const PluginAccountSummary(signedIn: true, creditBalance: 5),
    );
    await creditStore.addAlert(
      CreditAlert(
        id: 0,
        pluginId: id,
        kind: CreditAlertKind.unconfirmedSpend,
        creditsLost: 1,
        balanceBefore: 6,
        balanceAfter: 5,
        confirmedCredits: 0,
        itemIds: const [],
        raisedAt: DateTime.now().toUtc(),
      ),
    );
    await suspensionStore.write(
      PluginSuspension(
        pluginId: id,
        reason: SuspensionReason.unexplainedCreditDrop,
        since: DateTime.now().toUtc(),
      ),
    );
    logs.add(
      PluginLogEntry(
        pluginId: id,
        time: DateTime.now().toUtc(),
        level: PluginLogLevel.info,
        message: 'hello from $id',
      ),
    );
    await logs.flush();
  }

  Future<void> dispose() async {
    await accounts.dispose();
    await logs.dispose();
    await scheduler.dispose();
  }
}

/// What is still stored for [id] in every store (empty strings = clean).
Future<List<String>> _leftovers(_Process p, String id) async {
  final left = <String>[];
  if ((await p.storage.keys(id)).isNotEmpty) left.add('storage');
  // The seeded item is `token`; another plugin whose id extends this one
  // (`a.b.c` for `a.b`) has other keys, so test the exact ones.
  final items = p.world.keychain.items;
  if (items.containsKey('golpo.pluginindex.$id') ||
      items.containsKey('golpo.plugin.$id.token')) {
    left.add('keychain');
  }
  if (await p.cookies.jarFor(id).count() != 0) left.add('cookies');
  if ((await p.world.settings.valuesFor(id)).isNotEmpty) left.add('settings');
  final sync = await p.world.sync.load(id);
  if (sync.deferred) left.add('progress-sync');
  if ((await p.logs.stats(id)).entries != 0) left.add('logs');
  if (p.secrets.matcherFor(id) != SecretMatcher.empty) left.add('secrets');
  if (await p.creditStore.load(id) != null ||
      (await p.creditStore.loadAlerts()).any((a) => a.pluginId == id)) {
    left.add('credits');
  }
  if (await p.suspensionStore.read(id) != null) left.add('suspension');
  if (await p.accountCache.load(id) != null) left.add('account-cache');
  final metadataRows = await p.world.db
      .customSelect(
        'SELECT COUNT(*) AS n FROM plugin_book_metadata WHERE plugin_id = ?',
        variables: [Variable<String>(id)],
      )
      .getSingle();
  if (metadataRows.read<int>('n') != 0) left.add('book-metadata');
  return left;
}

Future<Map<String, String>> _nonPluginTables(LibraryDatabase db) async {
  final names = await db
      .customSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'plugin\\_%' ESCAPE '\\' "
        "AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\' ORDER BY name",
      )
      .get();
  final out = <String, String>{};
  for (final n in names) {
    final name = n.read<String>('name');
    final rows = await db.customSelect('SELECT * FROM "$name"').get();
    out[name] = ([for (final r in rows) r.data.toString()]..sort()).join('\n');
  }
  return out;
}

void main() {
  late TestSigningKey fp;
  late FirstPartyKeys firstParty;
  late _World world;
  late _Process proc;
  final extra = <_Process>[];

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    fp = await TestSigningKey.fromLabel(firstPartyLabel);
    firstParty = FirstPartyKeys.of([fp.key], productBuild: false);
  });

  setUp(() async {
    world = await _World.create();
    proc = _Process(world, firstParty);
  });

  tearDown(() async {
    await proc.dispose();
    for (final p in extra) {
      await p.dispose();
    }
    extra.clear();
    await world.close();
  });

  Future<void> expectGone(_Process p, String id) async {
    await expectNoTraceOf(p.world.root, p.world.db, id);
    expect(await _leftovers(p, id), isEmpty);
    expect(p.scheduler.pluginIds, isNot(contains(id)));
    expect(p.table.plugin(id), isNull);
    expect(await p.trust.pinFor(id), isNull);
  }

  group('happy path', () {
    test('a signed-in account plugin is signed out, wiped and gone', () async {
      const id = 'org.example.alpha';
      await proc.install(id, fp);
      await proc.seed(id);
      await proc.accounts.refresh(id); // signed in
      expect(await _leftovers(proc, id), hasLength(greaterThan(5)));

      final outcome = await proc.remover.remove(id);

      expect(outcome, isA<Removed>(), reason: '$outcome');
      final report = (outcome as Removed).report;
      expect(report.signOut, RemoteSignOut.done);
      expect(report.signOut.remoteSessionMayRemain, isFalse);
      expect(report.failedSteps, isEmpty);
      expect(report.steps.map((s) => s.name), [
        'runtime',
        'secure-storage',
        'key-value-storage',
        'cookies',
        'settings',
        'progress-sync-state',
        'secret-registry',
        'credit-ledger',
        'suspension',
        'book-metadata',
        'logs',
        'files',
      ]);
      await expectGone(proc, id);
      expect(proc.world.keychain.items, isEmpty);
      expect(Directory('${world.root.path}/removals').listSync(), isEmpty);
      expect(
        (await proc.accounts.account(id)).state,
        PluginAccountState.unknown,
      );
      final after = await proc.gateway.getAccount(id);
      expect(after.errorOrNull?.code, GatewayErrorCode.notInstalled);
    });

    test('removing an unknown id reports it and changes nothing', () async {
      expect(
        await proc.remover.remove('org.example.nobody'),
        isA<RemoveNotInstalled>(),
      );
      expect(await proc.remover.remove('../evil'), isA<RemoveFailed>());
    });

    test('a plugin that never signed in is removed without sign-out', () async {
      const id = 'org.example.quiet';
      await proc.install(id, fp);
      await proc.accounts.signOut(id); // known signed out
      final outcome = await proc.remover.remove(id) as Removed;
      expect(outcome.report.signOut, RemoteSignOut.notNeeded);
      await expectGone(proc, id);
    });

    test('the pin is deleted so a later package is a fresh install', () async {
      const id = 'org.example.pinned';
      await proc.install(id, fp);
      expect(await proc.trust.pinFor(id), isNotNull);
      await proc.remover.remove(id);
      expect(await proc.trust.pinFor(id), isNull);
    });

    test('a bundled plugin can be removed; its package is untouched', () async {
      const id = 'org.example.bundled';
      final bytes = buildZip(
        await signedPackageEntries(
          fp,
          bundle: utf8.encode(_js()),
          overrides: _overrides(id),
        ),
      );
      final source = _BundledSource(bytes);
      await proc.install(id, fp, source: source);
      await proc.seed(id);
      expect(await proc.remover.remove(id), isA<Removed>());
      await expectGone(proc, id);
      expect(source.bytes, bytes);
      // "Restore built-in plugins" installs it again, with empty stores.
      await proc.install(id, fp, source: source);
      expect(await _leftovers(proc, id), isEmpty);
    });
  });

  group('sign-out never blocks removal', () {
    Future<RemoveReport> removeWith(
      String js, {
      Future<void> Function(_Process p, String id)? before,
    }) async {
      const id = 'org.example.signout';
      await proc.install(id, fp, js: js);
      await proc.seed(id);
      await before?.call(proc, id);
      final outcome = await proc.remover.remove(id);
      expect(outcome, isA<Removed>(), reason: '$outcome');
      await expectGone(proc, id);
      return (outcome as Removed).report;
    }

    test('offline: the plugin reports a network error', () async {
      final report = await removeWith(_js(signOut: 'network'));
      expect(report.signOut, RemoteSignOut.failed);
      expect(report.signOutError, GatewayErrorCode.network);
      expect(report.signOut.remoteSessionMayRemain, isTrue);
    });

    test('the plugin throws', () async {
      final report = await removeWith(_js(signOut: 'throw'));
      expect(report.signOut, RemoteSignOut.failed);
      expect(report.signOutError, GatewayErrorCode.pluginFault);
    });

    test('the plugin has no signOut', () async {
      final report = await removeWith(_js(signOut: 'missing'));
      expect(report.signOut, RemoteSignOut.failed);
    });

    test('the plugin never answers: the watchdog ends it', () async {
      final report = await removeWith(_js(signOut: 'hang'));
      expect(report.signOut, RemoteSignOut.failed);
      expect(report.signOutError, GatewayErrorCode.pluginFault);
    });

    test('the plugin is slow: removal waits only for the bound', () async {
      final watch = Stopwatch()..start();
      final report = await removeWith(_js(signOut: 'slow'));
      expect(report.signOut, RemoteSignOut.timedOut);
      expect(report.signOut.remoteSessionMayRemain, isTrue);
      expect(watch.elapsed, lessThan(budget(const Duration(seconds: 5))));
    });

    test('the plugin is suspended', () async {
      final report = await removeWith(
        _js(),
        before: (p, id) =>
            p.scheduler.suspend(id, SuspensionReason.unexplainedCreditDrop),
      );
      expect(report.signOut, RemoteSignOut.failed);
      expect(report.signOutError, GatewayErrorCode.suspended);
    });

    test('the plugin is busy with a call that never ends', () async {
      const id = 'org.example.busy';
      await proc.install(id, fp, js: _js(getAccount: 'slow'));
      await proc.seed(id);
      final busy = proc.gateway.getAccount(id);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final outcome = await proc.remover.remove(id);
      expect(outcome, isA<Removed>(), reason: '$outcome');
      expect((outcome as Removed).report.signOut, RemoteSignOut.timedOut);
      expect(
        (await busy).errorOrNull?.code,
        GatewayErrorCode.notInstalled,
        reason: 'the running call was stopped',
      );
      await expectGone(proc, id);
    });

    test('the plugin is disabled (the gateway refuses it)', () async {
      final report = await removeWith(
        _js(),
        before: (p, id) async => p.table.put(
          GatewayPlugin(
            pluginId: id,
            capabilities: const {PluginCapability.account},
            allowlist: DomainAllowlist.parse(const ['*.mockstore.test']),
            enabled: false,
          ),
        ),
      );
      expect(report.signOut, RemoteSignOut.failed);
      expect(report.signOutError, GatewayErrorCode.disabled);
    });

    test('the bundle on disk is damaged', () async {
      final report = await removeWith(
        _js(),
        before: (p, id) async {
          final plugin = (await p.installed.byId(id))!;
          plugin.bundleFile(p.installer.layout).writeAsStringSync('tampered');
        },
      );
      expect(report.signOut, RemoteSignOut.failed);
    });

    test('the install record is damaged: no sign-out, still removed', () async {
      const id = 'org.example.damaged';
      await proc.install(id, fp);
      await proc.seed(id);
      await world.db.customUpdate(
        "UPDATE plugin_installs SET manifest_json = 'garbage' "
        'WHERE plugin_id = ?',
        variables: [const Variable<String>(id)],
        updates: const {},
      );
      final outcome = await proc.remover.remove(id);
      expect(outcome, isA<Removed>(), reason: '$outcome');
      expect((outcome as Removed).report.signOut, RemoteSignOut.notNeeded);
      await expectGone(proc, id);
    });
  });

  group('a wipe fails', () {
    final names = [
      'secure-storage',
      'key-value-storage',
      'cookies',
      'settings',
      'progress-sync-state',
      'secret-registry',
      'credit-ledger',
      'logs',
    ];
    for (final name in names) {
      test('$name: the others still run, the plugin is uninstalled, the '
          'retry finishes it', () async {
        const id = 'org.example.flaky';
        var failing = true;
        proc = _Process(
          world,
          firstParty,
          wrapWipes: (standard) => [
            for (final w in standard)
              if (w.name == name)
                RemovalWipe(name, (id) async {
                  if (failing) throw StateError('disk says no: $_token');
                  await w.wipe(id);
                })
              else
                w,
          ],
        );
        extra.add(proc);
        await proc.install(id, fp);
        await proc.seed(id);

        final outcome = await proc.remover.remove(id);

        expect(outcome, isA<RemovedWithLeftovers>(), reason: '$outcome');
        final report = (outcome as RemovedWithLeftovers).report;
        expect(report.failedSteps, [name]);
        expect(report.steps.singleWhere((s) => !s.ok).problem, 'StateError');
        expect('$outcome$report', isNot(contains(_token)));
        // Uninstalled and stopped whatever failed.
        expect(await proc.installed.contains(id), isFalse);
        expect(await proc.trust.pinFor(id), isNull);
        expect(proc.scheduler.pluginIds, isNot(contains(id)));
        expect(
          Directory('${world.root.path}/plugins/$id').existsSync(),
          isFalse,
        );
        // Every other store was wiped.
        final left = await _leftovers(proc, id);
        expect(left, hasLength(lessThanOrEqualTo(2)));
        expect(await proc.remover.isPending(id), isTrue);
        expect(await proc.remover.pendingIds(), [id]);

        failing = false;
        final retried = await proc.remover.finishPendingRemovals();
        expect(retried.single, isA<Removed>(), reason: '$retried');
        await expectGone(proc, id);
        expect(await proc.remover.finishPendingRemovals(), isEmpty);
      });
    }

    test('a locked keychain is surfaced, not reported as success', () async {
      const id = 'org.example.locked';
      await proc.install(id, fp);
      await proc.seed(id);
      world.keychain.failure = SecureStoreFailure.locked;
      final outcome = await proc.remover.remove(id);
      expect(outcome, isA<RemovedWithLeftovers>(), reason: '$outcome');
      expect((outcome as RemovedWithLeftovers).report.failedSteps, [
        'secure-storage',
      ]);
      expect(world.keychain.items.keys.any((k) => k.contains(id)), isTrue);

      world.keychain.failure = null;
      expect(
        (await proc.remover.finishPendingRemovals()).single,
        isA<Removed>(),
      );
      expect(world.keychain.items, isEmpty);
    });

    test('files that cannot be deleted stay pending', () async {
      const id = 'org.example.files';
      final plugin = await proc.install(id, fp);
      await proc.seed(id);
      final dir = Directory('${world.root.path}/plugins/$id');
      // A read-only parent makes the delete fail on POSIX.
      Process.runSync('chmod', ['555', dir.path]);
      try {
        final outcome = await proc.remover.remove(id);
        expect(outcome, isA<RemovedWithLeftovers>(), reason: '$outcome');
        expect((outcome as RemovedWithLeftovers).report.failedSteps, ['files']);
        expect(await proc.installed.contains(plugin.pluginId), isFalse);
      } finally {
        Process.runSync('chmod', ['755', dir.path]);
      }
      expect(
        (await proc.remover.finishPendingRemovals()).single,
        isA<Removed>(),
      );
      await expectGone(proc, id);
    });

    test('the row cannot be deleted: nothing was removed', () async {
      const id = 'org.example.rowfails';
      await proc.install(id, fp);
      await proc.seed(id);
      await world.db.customStatement('DROP TABLE plugin_key_pins');
      final outcome = await proc.remover.remove(id);
      expect(outcome, isA<RemoveFailed>(), reason: '$outcome');
      expect(await proc.installed.contains(id), isTrue);
      expect(await proc.remover.isPending(id), isFalse);
      expect(proc.scheduler.pluginIds, contains(id));
      expect(await _leftovers(proc, id), isNot(isEmpty));
    });
  });

  group('crash recovery', () {
    // Every point between steps. A crash is an exception out of the
    // observer; the restart is a new process on the same world, which runs
    // the installer's recovery and finishPendingRemovals.
    final points = <(RemoveStage, String?)>[
      (RemoveStage.signedOut, null),
      (RemoveStage.tombstoned, null),
      (RemoveStage.rowDeleted, null),
      (RemoveStage.stopped, null),
      for (final w in [
        'secure-storage',
        'key-value-storage',
        'cookies',
        'settings',
        'progress-sync-state',
        'secret-registry',
        'logs',
      ])
        (RemoveStage.wiped, w),
      (RemoveStage.filesDeleted, null),
    ];
    for (final (stage, detail) in points) {
      test(
        'crash after ${stage.name}${detail == null ? '' : ' $detail'}',
        () async {
          const id = 'org.example.crashy';
          const other = 'org.example.bystander';
          proc = _Process(
            world,
            firstParty,
            onStage: (s, d) async {
              if (s == stage && d == detail) throw _Crash();
            },
          );
          extra.add(proc);
          await proc.install(id, fp);
          await proc.install(other, fp);
          await proc.seed(id);
          await proc.seed(other);
          final otherKeychain = {
            for (final e in world.keychain.items.entries)
              if (e.key.contains(other)) e.key: e.value,
          };

          await expectLater(proc.remover.remove(id), throwsA(isA<_Crash>()));

          // Restart.
          final restarted = _Process(world, firstParty);
          extra.add(restarted);
          final recovery = await restarted.installer.recover();
          final finished = await restarted.remover.finishPendingRemovals();

          if (stage == RemoveStage.signedOut) {
            // Nothing destructive had happened: still installed, no marker.
            expect(finished, isEmpty);
            expect(await restarted.installed.contains(id), isTrue);
            // Awaited: the removal below deletes the files this check reads.
            expect(
              await restarted.installed.checkFiles(
                (await restarted.installed.byId(id))!,
                restarted.installer.layout,
              ),
              isA<InstalledFilesIntact>(),
            );
            expect(await restarted.remover.remove(id), isA<Removed>());
          } else {
            expect(finished.single, isA<Removed>(), reason: '$finished');
          }
          await expectGone(restarted, id);
          expect(recovery.damaged, isEmpty);
          // The bystander is untouched.
          expect(await restarted.installed.contains(other), isTrue);
          expect(await restarted.trust.pinFor(other), isNotNull);
          expect(await restarted.storage.get(other, 'k'), 'value-of-$other');
          expect(await restarted.secure.get(other, 'token'), '$_token-$other');
          expect(await restarted.cookies.jarFor(other).count(), 1);
          expect((await restarted.logs.stats(other)).entries, 1);
          expect({
            for (final e in world.keychain.items.entries)
              if (e.key.contains(other)) e.key: e.value,
          }, otherKeychain);
        },
      );
    }

    test(
      'a half-removed plugin is never loadable: the row goes first',
      () async {
        const id = 'org.example.half';
        proc = _Process(
          world,
          firstParty,
          onStage: (s, d) async {
            if (s == RemoveStage.rowDeleted) throw _Crash();
          },
        );
        extra.add(proc);
        await proc.install(id, fp);
        await expectLater(proc.remover.remove(id), throwsA(isA<_Crash>()));
        expect(await proc.installed.byId(id), isNull);
        // recover() alone (without finishPendingRemovals) deletes the files.
        final report = await proc.installer.recover();
        expect(report.removed, contains('plugins/$id'));
        expect(
          Directory('${world.root.path}/plugins/$id').existsSync(),
          isFalse,
        );
      },
    );

    test('a reinstall while the removal is pending is refused, and the '
        'removal finishes at the next start (task 5.30)', () async {
      const id = 'org.example.reborn';
      proc = _Process(
        world,
        firstParty,
        onStage: (s, d) async {
          if (s == RemoveStage.wiped && d == 'logs') throw _Crash();
        },
      );
      extra.add(proc);
      await proc.install(id, fp);
      await proc.seed(id);
      await expectLater(proc.remover.remove(id), throwsA(isA<_Crash>()));
      // Time passes; the user installs it again before the next start.
      final restarted = _Process(world, firstParty);
      extra.add(restarted);
      await restarted.installer.recover();
      expect(await restarted.remover.isPending(id), isTrue);
      final bytes = buildZip(
        await signedPackageEntries(
          fp,
          bundle: utf8.encode(_js()),
          overrides: _overrides(id),
        ),
      );
      var asked = false;
      final again = await restarted.installer.install(
        PackageBytesSource(bytes, name: '$id.golpo'),
        consent: (_) async {
          asked = true;
          return ConsentDecision.accept;
        },
      );
      expect(again, isA<RemovalPending>());
      expect(asked, isFalse);
      expect(await restarted.installed.contains(id), isFalse);
      expect(await restarted.trust.pinFor(id), isNull);

      final finished = await restarted.remover.finishPendingRemovals();
      expect(finished.single, isA<Removed>());
      expect(await _leftovers(restarted, id), isEmpty);
      expect(await restarted.remover.isPending(id), isFalse);
      await restarted.install(id, fp);
    });

    test('a tombstone for an id installed afresh since (by a build without '
        'the pending check) is dropped, not acted on', () async {
      const id = 'org.example.reborn';
      await proc.install(id, fp);
      await proc.seed(id);
      // What an older build left: a tombstone with another install time.
      final tombstone = proc.installer.layout.removalTombstone(id);
      await tombstone.parent.create(recursive: true);
      await tombstone.writeAsString('v1 1\n', flush: true);
      expect(await proc.remover.isPending(id), isTrue);

      final finished = await proc.remover.finishPendingRemovals();

      expect(finished.single, isA<RemoveSuperseded>());
      expect(await proc.installed.contains(id), isTrue);
      expect(await _leftovers(proc, id), isNot(isEmpty));
      expect(await proc.remover.isPending(id), isFalse);
    });
  });

  group('concurrency', () {
    test(
      'an install of the same id waits for the removal and is fresh',
      () async {
        const id = 'org.example.race';
        final gate = Completer<void>();
        final reached = Completer<void>();
        proc = _Process(
          world,
          firstParty,
          onStage: (s, d) async {
            if (s == RemoveStage.rowDeleted) {
              reached.complete();
              await gate.future;
            }
          },
        );
        extra.add(proc);
        final first = await proc.install(id, fp);
        await proc.seed(id);
        final bytes = buildZip(
          await signedPackageEntries(
            fp,
            bundle: utf8.encode(_js()),
            overrides: _overrides(id),
          ),
        );

        final removal = proc.remover.remove(id);
        await reached.future; // inside the lock, row deleted, wipes pending
        var consentAsked = false;
        final install = proc.installer.install(
          PackageBytesSource(bytes, name: 'again.golpo'),
          consent: (_) async {
            consentAsked = true;
            return ConsentDecision.accept;
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(
          await proc.installed.contains(id),
          isFalse,
          reason: 'the install cannot commit while the removal holds the lock',
        );
        gate.complete();

        expect(await removal, isA<Removed>());
        final outcome = await install;
        expect(outcome, isA<Installed>(), reason: '$outcome');
        expect(consentAsked, isTrue, reason: 'full consent');
        expect(await _leftovers(proc, id), isEmpty);
        expect(
          (outcome as Installed).plugin
              .directory(proc.installer.layout)
              .existsSync(),
          isTrue,
        );
        expect(first.pluginId, id);
      },
    );

    test('two removals of the same id share one run', () async {
      const id = 'org.example.twice';
      await proc.install(id, fp);
      final a = proc.remover.remove(id);
      final b = proc.remover.remove(id);
      expect(identical(a, b), isTrue);
      expect(await a, isA<Removed>());
      expect(await proc.remover.remove(id), isA<RemoveNotInstalled>());
    });
  });

  group('completeness', () {
    test('every plugin_ table and every wipe is seeded and cleared', () async {
      const id = 'org.example.full';
      await proc.install(id, fp);
      await proc.seed(id);
      await proc.accounts.refresh(id);
      final book = await DriftLibraryRepository(world.db)
          .createBook(const NewBook(title: 'b'));
      await LibraryBookMetadataStore(world.db)
          .save(book.id, id, EnrichmentState.noMatch, const []);

      // The plugin_* tables keyed by plugin id, against what is seeded here:
      // a new table makes this fail until it is seeded and wiped.
      const seeded = {
        'plugin_cookies',
        'plugin_credit_alerts',
        'plugin_credit_ledger',
        'plugin_installs',
        'plugin_key_pins',
        'plugin_kv',
        'plugin_logs',
        'plugin_settings',
        'plugin_suspensions',
        'plugin_account_cache',
        'plugin_book_metadata',
        'plugin_update_checks',
      };
      // The one documented exception: the bundled-seeding marker records
      // that a bundled plugin was seeded once, so a REMOVED bundled plugin
      // stays removed until the user restores it. Removal keeps it.
      const retained = {'plugin_bundled_seeded'};
      await world.db.customStatement(
        "INSERT INTO plugin_bundled_seeded VALUES ('$id', 1)",
      );
      await UpdateCheckStore(world.db)
          .save(id, checkedAt: DateTime.utc(2026), etag: '"x"');
      expect(
        await pluginIdTables(world.db),
        [...seeded, ...retained]..sort(),
        reason:
            'a plugin_* table with a plugin_id column is not covered by '
            'the removal completeness test',
      );
      for (final table in seeded) {
        final n = await world.db
            .customSelect(
              'SELECT COUNT(*) AS n FROM $table WHERE plugin_id = ?',
              variables: [const Variable<String>(id)],
            )
            .getSingle();
        expect(n.read<int>('n'), greaterThan(0), reason: '$table not seeded');
      }
      expect(
        proc.remover.wipes.map((w) => w.name),
        containsAll([
          'secure-storage',
          'key-value-storage',
          'cookies',
          'settings',
          'progress-sync-state',
          'secret-registry',
          'credit-ledger',
          'suspension',
          'book-metadata',
          'logs',
        ]),
      );
      expect(await _leftovers(proc, id), hasLength(11));
      expect(world.keychain.items, isNotEmpty);

      expect(await proc.remover.remove(id), isA<Removed>());

      final marker = await world.db
          .customSelect('SELECT plugin_id FROM plugin_bundled_seeded')
          .get();
      expect(marker.map((r) => r.read<String>('plugin_id')), [id]);
      // Cleared only here, so the generic no-trace check below sees the rest.
      await world.db.customStatement('DELETE FROM plugin_bundled_seeded');
      await expectGone(proc, id);
      expect(world.keychain.items, isEmpty);
      for (final table in await pluginIdTables(world.db)) {
        final rows = await world.db.customSelect('SELECT * FROM $table').get();
        expect(rows, isEmpty, reason: table);
      }
    });

    test(
      'the check fails for a plugin_ table removal does not clear',
      () async {
        const id = 'org.example.leaky';
        await proc.install(id, fp);
        await world.db.customStatement(
          'CREATE TABLE plugin_future (plugin_id TEXT NOT NULL, v TEXT)',
        );
        await world.db.customStatement(
          "INSERT INTO plugin_future VALUES ('$id', 'x')",
        );
        expect(await pluginIdTables(world.db), contains('plugin_future'));
        expect(await proc.remover.remove(id), isA<Removed>());
        await expectLater(
          expectNoTraceOf(world.root, world.db, id),
          throwsA(isA<TestFailure>()),
        );
      },
    );

    test('a leftover tombstone or file is a trace', () async {
      const id = 'org.example.marker';
      Directory('${world.root.path}/removals').createSync(recursive: true);
      File('${world.root.path}/removals/$id').writeAsStringSync('v1 0');
      await expectLater(
        expectNoTraceOf(world.root, world.db, id),
        throwsA(isA<TestFailure>()),
      );
    });
  });

  group('isolation', () {
    for (final removeFirst in ['org.dot.a.b', 'org.dot.a.b.c']) {
      test(
        'removing $removeFirst leaves its dotted neighbour intact',
        () async {
          const ab = 'org.dot.a.b';
          const abc = 'org.dot.a.b.c';
          final victim = removeFirst;
          final keep = victim == ab ? abc : ab;
          await proc.install(ab, fp);
          await proc.install(abc, fp);
          await proc.seed(ab);
          await proc.seed(abc);
          await proc.accounts.refresh(keep);
          final keptTables = await InstallState.capture(world.root, world.db);
          final keptKeychain = {
            for (final e in world.keychain.items.entries)
              if (e.key == 'golpo.pluginindex.$keep' ||
                  e.key == 'golpo.plugin.$keep.token')
                e.key: e.value,
          };
          expect(keptKeychain, isNotEmpty);

          expect(await proc.remover.remove(victim), isA<Removed>());

          await expectGone(proc, victim);
          // The neighbour still has all it had.
          expect(await proc.installed.contains(keep), isTrue);
          expect(await proc.trust.pinFor(keep), isNotNull);
          expect(await proc.storage.get(keep, 'k'), 'value-of-$keep');
          expect(await proc.secure.get(keep, 'token'), '$_token-$keep');
          expect(await proc.cookies.jarFor(keep).count(), 1);
          expect(await proc.world.settings.valuesFor(keep), {
            'quality': 'high',
          });
          expect((await proc.world.sync.load(keep)).deferred, isTrue);
          expect((await proc.logs.stats(keep)).entries, 1);
          expect(proc.secrets.matcherFor(keep), isNot(SecretMatcher.empty));
          expect({
            for (final e in world.keychain.items.entries)
              if (e.key == 'golpo.pluginindex.$keep' ||
                  e.key == 'golpo.plugin.$keep.token')
                e.key: e.value,
          }, keptKeychain);
          final after = await InstallState.capture(world.root, world.db);
          for (final entry in keptTables.entries.entries) {
            if (entry.key == 'plugins/$keep' ||
                entry.key.startsWith('plugins/$keep/')) {
              expect(after.entries[entry.key], entry.value, reason: entry.key);
            }
          }
          // And it still runs.
          final account = await proc.gateway.getAccount(keep);
          expect(account, isA<GatewaySuccess<PluginAccountSummary>>());
        },
      );
    }
  });

  group('reinstall', () {
    test(
      'the same id again is a fresh install: consent, empty stores',
      () async {
        const id = 'org.example.again';
        await proc.install(id, fp);
        await proc.seed(id);
        await proc.remover.remove(id);

        ConsentRequest? asked;
        final again = await proc.install(
          id,
          fp,
          consent: (r) async {
            asked = r;
            return ConsentDecision.accept;
          },
        );

        expect(asked, isNotNull, reason: 'full consent again');
        expect(asked!.pluginId, id);
        expect(await _leftovers(proc, id), isEmpty);
        expect(await proc.secure.get(id, 'token'), isNull);
        expect(await proc.storage.get(id, 'k'), isNull);
        expect((await proc.trust.pinFor(id))!.revision, 1);
        expect(again.version, isNotEmpty);
      },
    );
  });

  group('downloaded books are kept', () {
    test('the library is untouched and still names the plugin', () async {
      const id = 'org.example.books';
      await proc.install(id, fp);
      await proc.seed(id);
      final now = DateTime.utc(2026, 12, 10);
      for (final book in ['book-1', 'book-2']) {
        await world.db
            .into(world.db.items)
            .insert(
              ItemsCompanion.insert(
                id: book,
                kind: ItemKind.book,
                title: 'Dracula $book',
                addedAt: now,
                sourceId: const Value(id),
              ),
            );
        await world.db
            .into(world.db.bookParts)
            .insert(
              BookPartsCompanion.insert(
                id: '$book-part',
                bookId: book,
                partIndex: 0,
                relativePath: '$book/part1.mp3',
                durationMs: const Value(1000),
              ),
            );
      }
      // The host-owned content key of a downloaded book.
      world.keychain.seed('golpo.book.book-1.key', 'content-key-bytes');
      final before = await _nonPluginTables(world.db);
      expect(before['items'], contains('book-1'));

      expect(await proc.remover.remove(id), isA<Removed>());

      expect(await _nonPluginTables(world.db), before);
      expect(world.keychain.items, {
        'golpo.book.book-1.key': 'content-key-bytes',
      });
      final sources = await world.db
          .customSelect('SELECT source_id FROM items')
          .get();
      expect(sources.map((r) => r.read<String>('source_id')), [id, id]);
    });
  });

  group('spend confirmations', () {
    test('an outstanding confirmation cannot buy through a removed '
        'plugin', () async {
      const id = 'org.example.spender';
      await proc.install(id, fp);
      final issuer = SpendConfirmationIssuer();
      final confirmation = issuer.issueAfterUserConfirmed(
        SpendOffer.fromDetails(
          id,
          const PluginBookDetails(
            item: PluginBookItem(
              id: 'b1',
              title: 'Dracula',
              authors: ['Bram Stoker'],
              availability: CreditAvailability(1),
            ),
            acquireMethods: [AcquireMethod.credit],
          ),
          pluginGeneration: proc.gateway.scheduler.generationOf(id).number,
        )!,
      );
      await proc.remover.remove(id);
      final result = await proc.gateway.acquire(
        id,
        'b1',
        'credit',
        confirmation,
      );
      expect(result.errorOrNull?.code, GatewayErrorCode.notInstalled);
      expect(confirmation.isSpent, isTrue);
    });
  });
}

final class _BundledSource implements InstallSource {
  _BundledSource(this.bytes);
  final List<int> bytes;

  @override
  InstallSourceKind get kind => InstallSourceKind.bundled;

  @override
  String get origin => 'bundled';

  @override
  Stream<List<int>> open() => Stream.value(bytes);
}
