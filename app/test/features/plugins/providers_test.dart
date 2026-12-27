import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart'
    show PluginHostUnavailableError, pluginHostUnavailableReason;
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_settings.dart';
import 'package:golpo/features/plugins/providers/plugin_settings_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// A scripted host behind the port. The streams are the fake's own, so the
/// tests can check that no listener is left after the container is disposed.
class FakeHost implements PluginHostPort {
  @override
  BundledPluginMode bundledPlugins = BundledPluginMode.seed;

  final changes = StreamController<void>.broadcast();
  final accountStream = StreamController<PluginAccountChange>.broadcast();
  final alertStream = StreamController<void>.broadcast();

  List<PluginInstallInfo> infos = [];
  List<PluginStatus> status = [];
  Map<String, PluginAccountSnapshot> accounts = {};
  List<CreditAlert> alerts = [];
  List<BundledPluginPackage> packages = [];
  Set<String> seeded = {};

  Object? failInstalled;
  Object? failAlerts;
  Object? failAccount;
  GatewayResult<PluginAccountSnapshot>? refreshResult;
  Object? refreshThrows;
  EnableOutcome enableOutcome = const Enabled();
  DisableOutcome disableOutcome = const Disabled();
  RemoveOutcome removeOutcome = const RemoveNotInstalled('x');
  Object? actionThrows;
  BundledSeedReport restoreReport = BundledSeedReport(const []);
  final acknowledged = <int>[];
  var installedReads = 0;
  Duration loadDelay = Duration.zero;

  Future<void> close() => Future.wait([
    changes.close(),
    accountStream.close(),
    alertStream.close(),
  ]);

  bool get hasListeners =>
      changes.hasListener ||
      accountStream.hasListener ||
      alertStream.hasListener;

  @override
  Stream<void> get pluginChanges => changes.stream;
  @override
  Stream<PluginAccountChange> get accountChanges => accountStream.stream;
  @override
  Stream<void> get creditAlertChanges => alertStream.stream;

  @override
  Future<List<PluginInstallInfo>> installedPlugins() async {
    installedReads++;
    if (loadDelay > Duration.zero) await Future<void>.delayed(loadDelay);
    if (failInstalled != null) throw failInstalled!;
    return List.of(infos);
  }

  @override
  Future<List<PluginStatus>> statuses() async => List.of(status);

  @override
  Future<PluginAccountSnapshot> account(String pluginId) async {
    if (failAccount != null) throw failAccount!;
    return accounts[pluginId] ?? PluginAccountSnapshot.unknown;
  }

  @override
  Future<GatewayResult<PluginAccountSnapshot>> refreshAccount(
    String pluginId,
  ) async {
    if (refreshThrows != null) throw refreshThrows!;
    return refreshResult ??
        GatewaySuccess(accounts[pluginId] ?? PluginAccountSnapshot.unknown);
  }

  @override
  Future<List<CreditAlert>> creditAlerts({
    String? pluginId,
    bool includeAcknowledged = false,
  }) async {
    if (failAlerts != null) throw failAlerts!;
    return [
      for (final a in alerts)
        if ((pluginId == null || a.pluginId == pluginId) &&
            (includeAcknowledged || !a.acknowledged))
          a,
    ];
  }

  @override
  Future<bool> acknowledgeCreditAlert(int id) async {
    if (actionThrows != null) throw actionThrows!;
    final i = alerts.indexWhere((a) => a.id == id);
    if (i < 0) return false;
    acknowledged.add(id);
    final a = alerts[i];
    alerts[i] = _alert(
      id: a.id,
      pluginId: a.pluginId,
      raisedAt: a.raisedAt,
      acknowledged: true,
    );
    alertStream.add(null);
    return true;
  }

  @override
  Future<List<BundledPluginPackage>> bundledPackages() async =>
      List.of(packages);

  @override
  Future<Set<String>> seededBundledIds() async => Set.of(seeded);

  @override
  Future<BundledSeedReport> restoreBuiltIns() async {
    if (actionThrows != null) throw actionThrows!;
    return restoreReport;
  }

  @override
  Future<EnableOutcome> enable(String pluginId) async {
    if (actionThrows != null) throw actionThrows!;
    return enableOutcome;
  }

  @override
  Future<DisableOutcome> disable(String pluginId) async {
    if (actionThrows != null) throw actionThrows!;
    return disableOutcome;
  }

  @override
  Future<RemoveOutcome> remove(String pluginId) async {
    if (actionThrows != null) throw actionThrows!;
    return removeOutcome;
  }
}

PluginInstallInfo _info(
  String id, {
  String? name,
  String version = '1.0.0',
  PluginTrust trust = PluginTrust.firstParty,
  Set<PluginCapability> capabilities = const {PluginCapability.search},
}) => PluginInstallInfo(
  pluginId: id,
  name: name ?? id,
  version: version,
  trust: trust,
  publisher: 'Pub $id',
  capabilities: capabilities,
);

PluginStatus _status(
  String id, {
  PluginState state = const PluginEnabled(),
  PluginSuspension? suspension,
}) => PluginStatus(
  pluginId: id,
  state: state,
  userEnabled: state is PluginEnabled,
  suspension: suspension,
);

CreditAlert _alert({
  required int id,
  required String pluginId,
  required DateTime raisedAt,
  bool acknowledged = false,
  CreditAlertKind kind = CreditAlertKind.unconfirmedSpend,
}) => CreditAlert(
  id: id,
  pluginId: pluginId,
  kind: kind,
  creditsLost: 2,
  balanceBefore: 5,
  balanceAfter: 3,
  confirmedCredits: 0,
  itemIds: const [],
  raisedAt: raisedAt,
  acknowledgedAt: acknowledged ? raisedAt : null,
);

BundledPluginPackage _package(String id, String version, {String? name}) =>
    BundledPluginPackage(
      id: id,
      version: version,
      name: name,
      open: () => const Stream<List<int>>.empty(),
    );

PluginLock _lock() => const PluginLock(
  pluginId: 'a',
  scope: RevocationScope.plugin,
  subject: 'a',
  reason: 'Security problem',
);

class _SettingsPort implements PluginSettingsPort {
  _SettingsPort(this.values);

  final Map<String, Object?> values;
  final changes = StreamController<void>.broadcast();
  var readThrows = false;
  var writeThrows = false;
  var status = SettingWriteStatus.saved;

  Future<void> close() => changes.close();

  @override
  Stream<void> settingsChanges(String pluginId) => changes.stream;

  @override
  Future<Map<String, Object?>> readSettings(String pluginId) async {
    if (readThrows) throw StateError('read');
    return {...values};
  }

  @override
  Future<SettingWriteStatus> writeSetting(
    String pluginId,
    String key,
    Object value,
  ) async {
    if (writeThrows) throw StateError('write');
    if (status == SettingWriteStatus.saved) values[key] = value;
    return status;
  }

  @override
  Future<SettingWriteStatus> resetSetting(String pluginId, String key) async {
    if (writeThrows) throw StateError('write');
    if (status == SettingWriteStatus.saved) values.remove(key);
    return status;
  }

  @override
  Future<bool> isSecretSet(String pluginId, String key) async => false;
  @override
  Future<SecretWriteStatus> writeSecret(
    String pluginId,
    String key,
    String value,
  ) async => SecretWriteStatus.saved;
  @override
  Future<SecretWriteStatus> removeSecret(String pluginId, String key) async =>
      SecretWriteStatus.saved;
}

Future<void> _pump() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

ProviderContainer _container(FakeHost host) {
  final c = ProviderContainer(
    overrides: [pluginHostPortProvider.overrideWithValue(host)],
  );
  addTearDown(c.dispose);
  return c;
}

/// Keeps [provider] alive and returns a reader of its latest value.
ProviderSubscription<AsyncValue<T>> _keep<T>(
  ProviderContainer c,
  ProviderListenable<AsyncValue<T>> provider,
) => c.listen(provider, (_, _) {});

void main() {
  late FakeHost host;
  setUp(() {
    host = FakeHost();
    addTearDown(() => host.close());
  });

  group('host port', () {
    test('an unavailable host fails every read with its reason', () async {
      final c = ProviderContainer(
        overrides: [
          pluginHostProvider.overrideWith(
            (ref) async => const PluginHostUnavailable('No keys'),
          ),
        ],
      );
      addTearDown(c.dispose);
      await expectLater(
        c.read(pluginHostPortProvider).installedPlugins(),
        throwsA(
          isA<PluginHostUnavailableError>().having(
            (e) => e.reason,
            'reason',
            'No keys',
          ),
        ),
      );
    });

    test('a screen provider reports the unavailable host as an error state '
        'with the reason', () async {
      final c = ProviderContainer(
        overrides: [
          pluginHostProvider.overrideWith(
            (ref) async => const PluginHostUnavailable('No keys'),
          ),
        ],
      );
      addTearDown(c.dispose);
      final sub = _keep(c, installedPluginsProvider);
      await pumpEventQueue();
      expect(sub.read().hasError, isTrue);
      expect(pluginHostUnavailableReason(sub.read().error!), 'No keys');
    });

    test(
      'a host that is still starting leaves the screen provider loading',
      () async {
        final start = Completer<PluginHostHandle>();
        final c = ProviderContainer(
          overrides: [pluginHostProvider.overrideWith((ref) => start.future)],
        );
        addTearDown(c.dispose);
        final sub = _keep(c, installedPluginsProvider);
        await pumpEventQueue();
        expect(sub.read().isLoading, isTrue);
      },
    );
  });

  group('state mapping', () {
    test('every PluginState subtype has a UI state', () {
      final states = <PluginState>[
        const PluginEnabled(),
        const PluginDisabledByUser(),
        const PluginNeedsUpdate(
          NeedsUpdateKind.appTooOld,
          PackageError(PackageErrorCode.packageApiTooNew),
        ),
        const PluginNeedsUpdate(
          NeedsUpdateKind.pluginTooOld,
          PackageError(PackageErrorCode.packageApiUnsupported),
        ),
        const PluginInstallDamaged('hash-mismatch'),
        PluginLocked(_lock()),
        const PluginRevocationUnverified(),
      ];
      // Exhaustive: adding a PluginState subtype breaks this switch.
      String describe(PluginState s) => switch (s) {
        PluginEnabled() => 'enabled',
        PluginDisabledByUser() => 'disabled',
        PluginNeedsUpdate() => 'needs-update',
        PluginInstallDamaged() => 'damaged',
        PluginLocked() => 'locked',
        PluginRevocationUnverified() => 'unverified',
      };
      String ui(PluginUiState s) => switch (s) {
        PluginUiEnabled() => 'enabled',
        PluginUiDisabled() => 'disabled',
        PluginUiNeedsUpdate() => 'needs-update',
        PluginUiDamaged() => 'damaged',
        PluginUiLocked() => 'locked',
        PluginUiRevocationUnverified() => 'unverified',
      };
      for (final s in states) {
        expect(ui(mapPluginState(s)), describe(s));
      }
      final locked = mapPluginState(PluginLocked(_lock())) as PluginUiLocked;
      expect(locked.reason, 'Security problem');
      expect(locked.message, 'Disabled by Golpo: Security problem');
      expect(
        (mapPluginState(states[2]) as PluginUiNeedsUpdate).need,
        PluginUpdateNeed.updateApp,
      );
      expect(
        (mapPluginState(states[3]) as PluginUiNeedsUpdate).need,
        PluginUpdateNeed.updatePlugin,
      );
      expect(
        (mapPluginState(states[4]) as PluginUiDamaged).reason,
        'hash-mismatch',
      );
    });
  });

  group('installedPluginsProvider', () {
    test('loads, joins record and status, and sorts by name then id', () async {
      host
        ..infos = [
          _info('z.one', name: 'alpha'),
          _info('a.two', name: 'Alpha'),
          _info('m.three', name: 'Beta', trust: PluginTrust.unverified),
        ]
        ..status = [
          _status('z.one'),
          _status('a.two', state: const PluginDisabledByUser()),
          _status('m.three'),
        ];
      final c = _container(host);
      final sub = _keep(c, installedPluginsProvider);
      expect(sub.read().isLoading, isTrue);
      await _pump();
      final list = sub.read().requireValue;
      expect(list.map((p) => p.pluginId), ['a.two', 'z.one', 'm.three']);
      expect(list[0].state, isA<PluginUiDisabled>());
      expect(list[0].publisher, 'Pub a.two');
      expect(list[2].trust, PluginTrust.unverified);
      expect(list[1].version, '1.0.0');
    });

    test('an empty host gives an empty list', () async {
      final c = _container(host);
      final sub = _keep(c, installedPluginsProvider);
      await _pump();
      expect(sub.read().requireValue, isEmpty);
    });

    test('follows install, disable, lock, suspension, needs-update, damaged and removal', () async {
      final c = _container(host);
      final sub = _keep(c, installedPluginsProvider);
      await _pump();

      Future<InstalledPluginView?> change(
        List<PluginInstallInfo> infos,
        List<PluginStatus> status,
      ) async {
        host
          ..infos = infos
          ..status = status;
        host.changes.add(null);
        await _pump();
        return sub.read().requireValue.firstOrNull;
      }

      final i = [_info('a')];
      expect((await change(i, [_status('a')]))!.state, isA<PluginUiEnabled>());
      expect(
        (await change(i, [
          _status('a', state: const PluginDisabledByUser()),
        ]))!.state,
        isA<PluginUiDisabled>(),
      );
      final locked = await change(i, [
        _status('a', state: PluginLocked(_lock())),
      ]);
      expect(
        (locked!.state as PluginUiLocked).message,
        contains('Security problem'),
      );
      final paused = await change(i, [
        _status(
          'a',
          suspension: PluginSuspension(
            pluginId: 'a',
            reason: SuspensionReason.unexplainedCreditDrop,
            since: DateTime.utc(2026),
          ),
        ),
      ]);
      expect(paused!.isSuspended, isTrue);
      expect(
        paused.suspension!.kind,
        PluginSuspensionKind.unexplainedCreditDrop,
      );
      expect(paused.state, isA<PluginUiEnabled>());
      final needs = await change(i, [
        _status(
          'a',
          state: const PluginNeedsUpdate(
            NeedsUpdateKind.appTooOld,
            PackageError(PackageErrorCode.packageApiTooNew),
          ),
        ),
      ]);
      expect(needs!.state, isA<PluginUiNeedsUpdate>());
      final damaged = await change(i, [
        _status('a', state: const PluginInstallDamaged('missing')),
      ]);
      expect(damaged!.state, isA<PluginUiDamaged>());
      final unverified = await change(i, [
        _status('a', state: const PluginRevocationUnverified()),
      ]);
      expect(unverified!.state, isA<PluginUiRevocationUnverified>());
      expect(await change(const [], const []), isNull);
    });

    test(
      'a damaged record without a readable manifest is never first-party',
      () async {
        host.status = [
          _status(
            'broken',
            state: const PluginInstallDamaged('record-invalid'),
          ),
        ];
        final c = _container(host);
        final sub = _keep(c, installedPluginsProvider);
        await _pump();
        final p = sub.read().requireValue.single;
        expect(p.name, 'broken');
        expect(p.trust, PluginTrust.unverified);
        expect(p.version, isNull);
      },
    );

    test(
      'a failing read is an error state, and the next event recovers',
      () async {
        host.failInstalled = StateError('db closed');
        final c = _container(host);
        final sub = _keep(c, installedPluginsProvider);
        await _pump();
        expect(sub.read().hasError, isTrue);
        host
          ..failInstalled = null
          ..infos = [_info('a')]
          ..status = [_status('a')];
        host.changes.add(null);
        await _pump();
        expect(sub.read().requireValue, hasLength(1));
      },
    );

    test('events during a load are coalesced into one more load', () async {
      host
        ..infos = [_info('a')]
        ..status = [_status('a')];
      final c = _container(host);
      _keep(c, installedPluginsProvider);
      await _pump();
      host.loadDelay = const Duration(milliseconds: 20);
      final before = host.installedReads;
      host.changes
        ..add(null)
        ..add(null)
        ..add(null);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(host.installedReads - before, 2);
    });
  });

  group('pluginStatusProvider', () {
    test('returns one plugin, or null when unknown, and updates', () async {
      host
        ..infos = [_info('a')]
        ..status = [_status('a')];
      final c = _container(host);
      final a = _keep(c, pluginStatusProvider('a'));
      final b = _keep(c, pluginStatusProvider('b'));
      await _pump();
      expect(a.read().requireValue!.pluginId, 'a');
      expect(b.read().requireValue, isNull);
      host.status = [_status('a', state: const PluginDisabledByUser())];
      host.changes.add(null);
      await _pump();
      expect(a.read().requireValue!.state, isA<PluginUiDisabled>());
    });

    test('carries the access declared by the install record', () async {
      host
        ..infos = [
          const PluginInstallInfo(
            pluginId: 'a',
            name: 'a',
            version: '1.0.0',
            trust: PluginTrust.unverified,
            publisher: 'P',
            capabilities: {PluginCapability.account},
            networkDomains: ['api.x.test', '*.cdn.x.test'],
            signInDomains: ['login.x.test'],
            usesSecureStorage: true,
          ),
          _info('b'),
        ]
        ..status = [_status('a'), _status('b')];
      final c = _container(host);
      final a = _keep(c, pluginStatusProvider('a'));
      final b = _keep(c, pluginStatusProvider('b'));
      await _pump();
      final view = a.read().requireValue!;
      expect(view.networkDomains, ['api.x.test', '*.cdn.x.test']);
      expect(view.signInDomains, ['login.x.test']);
      expect(view.usesSecureStorage, isTrue);
      final none = b.read().requireValue!;
      expect(none.networkDomains, isEmpty);
      expect(none.signInDomains, isEmpty);
      expect(none.usesSecureStorage, isFalse);
    });

    test('shows the error of the list', () async {
      host.failInstalled = StateError('x');
      final c = _container(host);
      final a = _keep(c, pluginStatusProvider('a'));
      await _pump();
      expect(a.read().hasError, isTrue);
    });
  });

  group('accounts', () {
    final at = DateTime.utc(2026, 5, 1);

    test(
      'only account-capable plugins get an entry, with their summary',
      () async {
        host
          ..infos = [
            _info('shop', capabilities: {PluginCapability.account}),
            _info('plain'),
          ]
          ..status = [_status('shop'), _status('plain')]
          ..accounts = {
            'shop': PluginAccountSnapshot(
              state: PluginAccountState.signedIn,
              summary: const PluginAccountSummary(
                signedIn: true,
                displayName: 'Ann',
                creditBalance: 7,
                ownedCount: 3,
              ),
              updatedAt: at,
            ),
          };
        final c = _container(host);
        final sub = _keep(c, pluginAccountsProvider);
        await _pump();
        final entries = sub.read().requireValue;
        expect(entries.map((e) => e.plugin.pluginId), ['shop']);
        final account = entries.single.account.requireValue;
        expect(account.signIn, AccountSignIn.signedIn);
        expect(account.displayName, 'Ann');
        expect(account.creditBalance, 7);
        expect(account.ownedCount, 3);
        expect(account.updatedAt, at);
      },
    );

    test('maps every snapshot state', () {
      for (final s in PluginAccountState.values) {
        final v = AccountView.fromSnapshot(PluginAccountSnapshot(state: s));
        expect(v.signIn.name, s.name);
      }
    });

    test(
      'is loading first, then loaded, and an error when the read fails',
      () async {
        final c = _container(host);
        final ok = _keep(c, pluginAccountProvider('a'));
        expect(ok.read().isLoading, isTrue);
        await _pump();
        expect(ok.read().requireValue.signIn, AccountSignIn.unknown);

        host.failAccount = StateError('boom');
        final bad = _keep(c, pluginAccountProvider('b'));
        await _pump();
        expect(bad.read().hasError, isTrue);
      },
    );

    test('follows the account change stream for its plugin only', () async {
      final c = _container(host);
      final sub = _keep(c, pluginAccountProvider('a'));
      await _pump();
      host.accountStream
        ..add(
          const PluginAccountChange(
            'other',
            PluginAccountSnapshot(state: PluginAccountState.signedIn),
          ),
        )
        ..add(
          const PluginAccountChange(
            'a',
            PluginAccountSnapshot(state: PluginAccountState.authRequired),
          ),
        );
      await _pump();
      expect(sub.read().requireValue.signIn, AccountSignIn.authRequired);
    });

    test('refresh success updates the view', () async {
      final c = _container(host);
      final sub = _keep(c, pluginAccountProvider('a'));
      await _pump();
      host.refreshResult = GatewaySuccess(
        PluginAccountSnapshot(
          state: PluginAccountState.signedIn,
          summary: const PluginAccountSummary(
            signedIn: true,
            displayName: 'Bo',
            creditBalance: 1,
          ),
          updatedAt: at,
        ),
      );
      final outcome = await c
          .read(pluginAccountProvider('a').notifier)
          .refresh();
      expect(outcome, isA<AccountRefreshed>());
      final v = sub.read().requireValue;
      expect(v.displayName, 'Bo');
      expect(v.refreshing, isFalse);
    });

    test(
      'refresh failure keeps the last-known values and reports why',
      () async {
        host.accounts = {
          'a': PluginAccountSnapshot(
            state: PluginAccountState.signedIn,
            summary: const PluginAccountSummary(
              signedIn: true,
              displayName: 'Ann',
              creditBalance: 7,
            ),
            updatedAt: at,
          ),
        };
        final c = _container(host);
        final sub = _keep(c, pluginAccountProvider('a'));
        await _pump();
        host.refreshResult = const GatewayFailure(
          GatewayError(code: GatewayErrorCode.network, pluginId: 'a'),
        );
        final outcome = await c
            .read(pluginAccountProvider('a').notifier)
            .refresh();
        expect(outcome, isA<AccountRefreshFailed>());
        final v = sub.read().requireValue;
        expect(v.displayName, 'Ann');
        expect(v.creditBalance, 7);
        expect(v.refreshing, isFalse);
        expect(v.lastRefreshFailure!.kind, AccountRefreshFailureKind.offline);
      },
    );

    test('maps gateway error codes', () {
      AccountRefreshFailureKind kind(GatewayErrorCode code) =>
          mapAccountFailure(GatewayError(code: code, pluginId: 'a')).kind;
      expect(
        kind(GatewayErrorCode.authRequired),
        AccountRefreshFailureKind.signInNeeded,
      );
      expect(
        kind(GatewayErrorCode.rateLimited),
        AccountRefreshFailureKind.rateLimited,
      );
      expect(
        kind(GatewayErrorCode.suspended),
        AccountRefreshFailureKind.unavailable,
      );
      expect(
        kind(GatewayErrorCode.pluginFault),
        AccountRefreshFailureKind.other,
      );
    });

    test(
      'an exception in refresh becomes a failed outcome, not a throw',
      () async {
        final c = _container(host);
        final sub = _keep(c, pluginAccountProvider('a'));
        await _pump();
        host.refreshThrows = StateError('x');
        final outcome = await c
            .read(pluginAccountProvider('a').notifier)
            .refresh();
        expect(outcome, isA<AccountRefreshFailed>());
        expect(sub.read().requireValue.refreshing, isFalse);
      },
    );
  });

  group('credit alerts', () {
    final t0 = DateTime.utc(2026, 3);
    final t1 = DateTime.utc(2026, 3, 2);

    test(
      'lists unacknowledged alerts newest first with plugin names',
      () async {
        host
          ..infos = [_info('a', name: 'Alpha'), _info('b', name: 'Beta')]
          ..alerts = [
            _alert(id: 1, pluginId: 'a', raisedAt: t0),
            _alert(
              id: 2,
              pluginId: 'b',
              raisedAt: t1,
              kind: CreditAlertKind.exceededConfirmation,
            ),
            _alert(id: 3, pluginId: 'a', raisedAt: t1, acknowledged: true),
          ];
        final c = _container(host);
        final all = _keep(c, creditAlertsProvider);
        final forA = _keep(c, pluginCreditAlertsProvider('a'));
        await _pump();
        final list = all.read().requireValue;
        expect(list.map((a) => a.id), [2, 1]);
        expect(list.first.pluginName, 'Beta');
        expect(list.first.cause, CreditAlertCause.exceededConfirmation);
        expect(list.last.message, contains('Alpha'));
        expect(forA.read().requireValue.map((a) => a.id), [1]);
      },
    );

    test('a raised alert appears and an acknowledged one disappears', () async {
      host
        ..infos = [_info('a')]
        ..alerts = [_alert(id: 1, pluginId: 'a', raisedAt: t0)];
      final c = _container(host);
      final all = _keep(c, creditAlertsProvider);
      await _pump();
      host.alerts.add(_alert(id: 2, pluginId: 'a', raisedAt: t1));
      host.alertStream.add(null);
      await _pump();
      expect(all.read().requireValue, hasLength(2));

      final outcome = await c
          .read(pluginActionsProvider.notifier)
          .acknowledgeAlert(1);
      expect(outcome, AcknowledgeOutcome.acknowledged);
      await _pump();
      expect(host.acknowledged, [1]);
      expect(all.read().requireValue.map((a) => a.id), [2]);
    });

    test('acknowledging an unknown alert, and a failure, are typed', () async {
      final c = _container(host);
      final actions = c.read(pluginActionsProvider.notifier);
      expect(await actions.acknowledgeAlert(99), AcknowledgeOutcome.notFound);
      host.actionThrows = StateError('x');
      expect(await actions.acknowledgeAlert(1), AcknowledgeOutcome.failed);
    });

    test('a failing read is an error state', () async {
      host.failAlerts = StateError('x');
      final c = _container(host);
      final all = _keep(c, creditAlertsProvider);
      await _pump();
      expect(all.read().hasError, isTrue);
    });
  });

  group('built-in plugins', () {
    test(
      'available, installed, removed by the user, and update available',
      () async {
        host
          ..packages = [
            _package('new.one', '1.0.0', name: 'New One'),
            _package('gone.two', '1.0.0', name: 'Gone Two'),
            _package('have.three', '1.2.0'),
            _package('current.four', '1.0.0'),
          ]
          ..seeded = {'gone.two', 'have.three', 'current.four'}
          ..infos = [
            _info('have.three', name: 'Three', version: '1.0.0'),
            _info('current.four', name: 'Four'),
          ];
        final c = _container(host);
        final sub = _keep(c, builtInPluginsProvider);
        await _pump();
        final by = {for (final e in sub.read().requireValue) e.pluginId: e};
        expect(by['new.one']!.status, BuiltInStatus.available);
        expect(by['gone.two']!.status, BuiltInStatus.removedByUser);
        expect(by['have.three']!.status, BuiltInStatus.installed);
        expect(by['have.three']!.updateAvailable, isTrue);
        expect(by['have.three']!.installedVersion, '1.0.0');
        expect(by['have.three']!.name, 'Three');
        expect(by['current.four']!.updateAvailable, isFalse);
        // One that is not installed is shown by its name, not by its id.
        expect(by['new.one']!.name, 'New One');
        expect(by['gone.two']!.name, 'Gone Two');
        // Sorted by name, then id.
        expect(sub.read().requireValue.map((e) => e.pluginId), [
          'current.four',
          'gone.two',
          'new.one',
          'have.three',
        ]);
      },
    );

    test('updates when a built-in is installed', () async {
      host.packages = [_package('a', '1.0.0')];
      final c = _container(host);
      final sub = _keep(c, builtInPluginsProvider);
      await _pump();
      expect(sub.read().requireValue.single.status, BuiltInStatus.available);
      host
        ..infos = [_info('a')]
        ..seeded = {'a'};
      host.changes.add(null);
      await _pump();
      expect(sub.read().requireValue.single.status, BuiltInStatus.installed);
    });

    test('offering the plugins lists the same entries', () async {
      host
        ..bundledPlugins = BundledPluginMode.offer
        ..packages = [_package('a', '1.0.0')];
      final c = _container(host);
      final sub = _keep(c, builtInPluginsProvider);
      await _pump();
      expect(c.read(bundledPluginsOfferedProvider), isTrue);
      expect(sub.read().requireValue, hasLength(1));
    });

    test('restore reports what was installed and what failed', () async {
      host.restoreReport = BundledSeedReport([
        const BundledSeedResult('a', '1.0.0', BundledSeedStatus.installed),
        const BundledSeedResult('b', '1.0.0', BundledSeedStatus.current),
        const BundledSeedResult('c', '1.0.0', BundledSeedStatus.failed),
      ]);
      final c = _container(host);
      final outcome = await c
          .read(pluginActionsProvider.notifier)
          .restoreBuiltIns();
      final done = outcome as BuiltInsRestored;
      expect(done.restored, ['a']);
      expect(done.problems, ['c']);
      host.actionThrows = StateError('x');
      expect(
        await c.read(pluginActionsProvider.notifier).restoreBuiltIns(),
        isA<BuiltInsRestoreFailed>(),
      );
    });
  });

  group('actions', () {
    test('enable maps every outcome', () async {
      final c = _container(host);
      final actions = c.read(pluginActionsProvider.notifier);
      host.enableOutcome = const Enabled();
      expect((await actions.enable('a') as PluginToggled).enabled, isTrue);
      host.enableOutcome = const AlreadyEnabled();
      expect(await actions.enable('a'), isA<PluginToggleUnchanged>());
      host.enableOutcome = const EnableRefused(PluginRevocationUnverified());
      final refused = await actions.enable('a') as PluginToggleRefused;
      expect(refused.state, isA<PluginUiRevocationUnverified>());
      host.enableOutcome = const PluginUnknown();
      expect(await actions.enable('a'), isA<PluginToggleUnknown>());
      host.actionThrows = StateError('x');
      expect(await actions.enable('a'), isA<PluginToggleFailed>());
    });

    test('disable maps every outcome', () async {
      final c = _container(host);
      final actions = c.read(pluginActionsProvider.notifier);
      expect((await actions.disable('a') as PluginToggled).enabled, isFalse);
      host.disableOutcome = const AlreadyDisabled();
      expect(await actions.disable('a'), isA<PluginToggleUnchanged>());
      host.disableOutcome = const PluginUnknown();
      expect(await actions.disable('a'), isA<PluginToggleUnknown>());
      host.actionThrows = StateError('x');
      expect(await actions.disable('a'), isA<PluginToggleFailed>());
    });

    test('remove maps every outcome', () async {
      final c = _container(host);
      final actions = c.read(pluginActionsProvider.notifier);
      final clean = RemoveReport(
        signOut: RemoteSignOut.notNeeded,
        steps: const [],
      );
      final dirty = RemoveReport(
        signOut: RemoteSignOut.done,
        steps: const [RemoveStepResult('cookies', problem: 'IOException')],
      );
      host.removeOutcome = Removed('a', clean);
      expect(await actions.remove('a'), isA<PluginRemoved>());
      expect(
        (await actions.remove('a') as PluginRemoved).remoteSession,
        RemoteSessionStatus.notNeeded,
      );
      host.removeOutcome = RemovedWithLeftovers('a', dirty);
      final leftovers = await actions.remove('a') as PluginRemovedWithLeftovers;
      expect(leftovers.failedSteps, ['cookies']);
      expect(leftovers.remoteSession, RemoteSessionStatus.signedOut);
      for (final (host_, ui) in [
        (RemoteSignOut.failed, RemoteSessionStatus.failed),
        (RemoteSignOut.timedOut, RemoteSessionStatus.timedOut),
      ]) {
        host.removeOutcome = Removed(
          'a',
          RemoveReport(signOut: host_, steps: const []),
        );
        final out = await actions.remove('a') as PluginRemoved;
        expect(out.remoteSession, ui);
        expect(out.remoteSession.mayRemain, isTrue);
      }
      host.removeOutcome = const RemoveNotInstalled('a');
      expect(await actions.remove('a'), isA<PluginRemoveNotInstalled>());
      host.removeOutcome = const RemoveFailed('a', 'tombstone', 'IOException');
      expect(await actions.remove('a'), isA<PluginRemoveFailed>());
      host.removeOutcome = const RemoveSuperseded('a');
      expect(await actions.remove('a'), isA<PluginRemoveSuperseded>());
      host.actionThrows = StateError('x');
      expect(await actions.remove('a'), isA<PluginRemoveFailed>());
    });

    test('the busy set holds the plugin id while an action runs', () async {
      final c = _container(host);
      final seen = <Set<String>>[];
      c.listen(pluginActionsProvider, (_, next) => seen.add(next));
      await c.read(pluginActionsProvider.notifier).enable('a');
      expect(seen, [
        {'a'},
        <String>{},
      ]);
    });
  });

  group('settings', () {
    final region = SettingField(
      key: 'region',
      label: 'Region',
      type: SettingType.enumeration,
      defaultValue: 'us',
      options: const [
        SettingOption(value: 'us', label: 'US'),
        SettingOption(value: 'uk', label: 'UK'),
      ],
    );

    test(
      'the install record carries the declared schema to the view',
      () async {
        host
          ..infos = [
            PluginInstallInfo(
              pluginId: 'a',
              name: 'A',
              version: '1.0.0',
              trust: PluginTrust.firstParty,
              publisher: 'P',
              capabilities: const {},
              settings: [region],
            ),
          ]
          ..status = [_status('a')];
        final c = _container(host);
        _keep(c, installedPluginsProvider);
        await _pump();
        expect(c.read(pluginStatusProvider('a')).value!.settings, [region]);
      },
    );

    test('a record without settings has none', () async {
      host
        ..infos = [_info('a')]
        ..status = [_status('a')];
      final c = _container(host);
      _keep(c, installedPluginsProvider);
      await _pump();
      expect(c.read(pluginStatusProvider('a')).value!.settings, isEmpty);
    });

    test(
      'stored values follow the change stream and stop on dispose',
      () async {
        final port = _SettingsPort({'region': 'uk'});
        addTearDown(port.close);
        final c = ProviderContainer(
          overrides: [pluginSettingsPortProvider.overrideWithValue(port)],
        );
        c.listen(pluginStoredSettingsProvider('a'), (_, _) {});
        await _pump();
        expect(c.read(pluginStoredSettingsProvider('a')).value, {
          'region': 'uk',
        });
        port.values['region'] = 'us';
        port.changes.add(null);
        await _pump();
        expect(c.read(pluginStoredSettingsProvider('a')).value, {
          'region': 'us',
        });
        c.dispose();
        await _pump();
        expect(port.changes.hasListener, isFalse);
      },
    );

    test('a failing read is an error state', () async {
      final port = _SettingsPort({})..readThrows = true;
      addTearDown(port.close);
      final c = ProviderContainer(
        overrides: [pluginSettingsPortProvider.overrideWithValue(port)],
      );
      addTearDown(c.dispose);
      c.listen(pluginStoredSettingsProvider('a'), (_, _) {});
      await _pump();
      expect(c.read(pluginStoredSettingsProvider('a')).hasError, isTrue);
    });

    test('actions map the port result to a typed outcome', () async {
      final port = _SettingsPort({});
      addTearDown(port.close);
      final c = ProviderContainer(
        overrides: [pluginSettingsPortProvider.overrideWithValue(port)],
      );
      addTearDown(c.dispose);
      final actions = c.read(pluginSettingsActionsProvider);
      expect(await actions.save('a', region, 'uk'), isA<SettingSaved>());
      expect(port.values['region'], 'uk');
      // Checked before the port is called.
      expect(await actions.save('a', region, 'fr'), isA<SettingRejected>());
      expect(port.values['region'], 'uk');
      port.status = SettingWriteStatus.rejected;
      expect(await actions.save('a', region, 'us'), isA<SettingRejected>());
      port.status = SettingWriteStatus.notInstalled;
      expect(await actions.save('a', region, 'us'), isA<SettingSaveFailed>());
      expect(await actions.reset('a', 'region'), isA<SettingSaveFailed>());
      port.status = SettingWriteStatus.saved;
      expect(await actions.reset('a', 'region'), isA<SettingSaved>());
      expect(port.values, isEmpty);
      port.writeThrows = true;
      expect(await actions.save('a', region, 'uk'), isA<SettingSaveFailed>());
      expect(await actions.reset('a', 'region'), isA<SettingSaveFailed>());
    });

    test('the port reads the host handle: an unavailable host fails every '
        'read with its reason', () async {
      final c = ProviderContainer(
        overrides: [
          pluginHostProvider.overrideWith(
            (ref) async => const PluginHostUnavailable('No keys'),
          ),
        ],
      );
      addTearDown(c.dispose);
      await expectLater(
        c.read(pluginSettingsPortProvider).readSettings('a'),
        throwsA(
          isA<PluginHostUnavailableError>().having(
            (e) => e.reason,
            'reason',
            'No keys',
          ),
        ),
      );
    });
  });

  group('disposal', () {
    test(
      'no listener is left on the host after the container is disposed',
      () async {
        host
          ..infos = [
            _info('a', capabilities: {PluginCapability.account}),
          ]
          ..status = [_status('a')]
          ..packages = [_package('a', '1.0.0')];
        final c = ProviderContainer(
          overrides: [pluginHostPortProvider.overrideWithValue(host)],
        );
        c.listen(installedPluginsProvider, (_, _) {});
        c.listen(pluginAccountsProvider, (_, _) {});
        c.listen(creditAlertsProvider, (_, _) {});
        c.listen(builtInPluginsProvider, (_, _) {});
        await _pump();
        expect(host.changes.hasListener, isTrue);
        expect(host.accountStream.hasListener, isTrue);
        expect(host.alertStream.hasListener, isTrue);
        c.dispose();
        await _pump();
        expect(host.hasListeners, isFalse);
      },
    );
  });
}
