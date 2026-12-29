// `CreditLedger` (task 4.22 of add-plugin-runtime; design D16; plugin-host-api
// spec, "Credit balance monitoring"): the reconciliation rules on a fake
// clock, the database store and its migration, and the whole path through
// the real gateway, scheduler and QuickJS conformance plugin against the mock
// store.
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/https_harness.dart';
import '../support/mock_store.dart';

const _p = 'test.ledger.plugin';

/// Runs the feature's migration steps on a plain database.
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

final class _Log implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);

  List<PluginLogEntry> get audits => [
    for (final e in entries)
      if (e.fields?['audit'] == 'credit-drop') e,
  ];
}

/// The ledger under test with a fake clock and a recording suspender.
final class _Unit {
  _Unit({CreditLedgerStore? store}) {
    ledger = CreditLedger(
      suspender: (id, reason) async => suspended.add((id, reason)),
      store: store ?? InMemoryCreditLedgerStore(),
      logSink: log,
      now: () => clock,
    );
  }

  DateTime clock = DateTime.utc(2026, 12, 10, 12);
  final suspended = <(String, SuspensionReason)>[];
  final log = _Log();
  late final CreditLedger ledger;

  Future<CreditCheck> read(
    int? balance, {
    bool signedIn = true,
    String? name,
    String pluginId = _p,
  }) => ledger.observe(
    pluginId,
    PluginAccountSummary(
      signedIn: signedIn,
      creditBalance: balance,
      displayName: name,
    ),
  );

  Future<void> confirm(int credits, {String item = 'B001'}) =>
      ledger.confirmedSpend(_p, credits: credits, itemId: item);

  void advance(Duration d) => clock = clock.add(d);
}

CreditCheckOutcome _outcome(CreditCheck c) => c.outcome;

void main() {
  group('reconciliation', () {
    late _Unit u;
    setUp(() => u = _Unit());

    test(
      'confirmed spend: a drop equal to the confirmed cost is fine',
      () async {
        expect(_outcome(await u.read(3)), CreditCheckOutcome.baselineSet);
        await u.confirm(1);
        expect(_outcome(await u.read(2)), CreditCheckOutcome.confirmedSpend);
        expect(u.suspended, isEmpty);
        expect(await u.ledger.alerts(), isEmpty);
        expect(await u.ledger.baselineOf(_p), 2);
        expect(await u.ledger.allowancesOf(_p), isEmpty);
        expect(u.log.audits, isEmpty);
      },
    );

    test('unexplained drop: suspends, audits and alerts', () async {
      await u.read(3);
      u.advance(const Duration(minutes: 5));
      final check = await u.read(1);
      expect(check.outcome, CreditCheckOutcome.violation);
      expect(u.suspended, [(_p, SuspensionReason.unexplainedCreditDrop)]);
      final alert = check.alert!;
      expect(alert.kind, CreditAlertKind.unconfirmedSpend);
      expect(alert.creditsLost, 2);
      expect(alert.balanceBefore, 3);
      expect(alert.balanceAfter, 1);
      expect(alert.confirmedCredits, 0);
      expect(alert.previousReadAt, DateTime.utc(2026, 12, 10, 12));
      expect(alert.raisedAt, u.clock);
      expect(
        alert.describe('Mock Store'),
        'Mock Store used 2 credits without your confirmation',
      );
      expect(alert.hint, contains("store's website or another device"));
      expect(await u.ledger.alerts(pluginId: _p), [
        isA<CreditAlert>().having((a) => a.id, 'id', alert.id),
      ]);
      final audit = u.log.audits.single;
      expect(audit.level, PluginLogLevel.error);
      expect(audit.fromHost, isTrue);
      expect(audit.fields, {
        'audit': 'credit-drop',
        'kind': 'unconfirmed-spend',
        'balanceBefore': 3,
        'balanceAfter': 1,
        'drop': 2,
        'confirmed': 0,
        'unconfirmed': 2,
        'items': <String>[],
        'method': 'credit',
        'previousReadAt': '2026-12-10T12:00:00.000Z',
        'seenAt': '2026-12-10T12:05:00.000Z',
        'suspension': 'unexplained-credit-drop',
      });
      // The baseline follows the balance: the same drop is not reported twice.
      expect(_outcome(await u.read(1)), CreditCheckOutcome.unchanged);
      expect(u.suspended, hasLength(1));
    });

    test('larger drop: only the excess is unconfirmed', () async {
      await u.read(5);
      await u.confirm(1, item: 'B009');
      final check = await u.read(2);
      expect(check.outcome, CreditCheckOutcome.violation);
      final alert = check.alert!;
      expect(alert.kind, CreditAlertKind.exceededConfirmation);
      expect(alert.creditsLost, 2);
      expect(alert.confirmedCredits, 1);
      expect(alert.itemIds, ['B009']);
      expect(
        alert.describe('Mock Store'),
        'Mock Store used 2 credits more than you confirmed',
      );
      expect(u.suspended.single.$2, SuspensionReason.unexplainedCreditDrop);
      expect(u.log.audits.single.fields?['items'], ['B009']);
      expect(u.log.audits.single.fields?['confirmed'], 1);
    });

    test('one credit names the singular', () async {
      await u.read(5);
      final alert = (await u.read(4)).alert!;
      expect(
        alert.describe('Mock Store'),
        'Mock Store used 1 credit without your confirmation',
      );
    });

    test('refund after an acquire: recorded, never an alert', () async {
      await u.read(3);
      await u.confirm(1);
      await u.read(2);
      expect(_outcome(await u.read(3)), CreditCheckOutcome.increased);
      expect(await u.ledger.baselineOf(_p), 3);
      expect(u.suspended, isEmpty);
      expect(await u.ledger.alerts(), isEmpty);
      expect(
        u.log.entries.map((e) => e.message),
        contains('credit ledger: credit balance rose by 1 (refund or grant)'),
      );
    });

    test('a monthly grant resets the baseline upwards', () async {
      await u.read(3);
      expect(_outcome(await u.read(13)), CreditCheckOutcome.increased);
      final check = await u.read(12);
      expect(check.outcome, CreditCheckOutcome.violation);
      expect(check.alert!.balanceBefore, 13);
      expect(check.alert!.creditsLost, 1);
    });

    test('an absent balance or a signed-out read is not compared and keeps '
        'the baseline', () async {
      await u.read(5);
      expect(_outcome(await u.read(null)), CreditCheckOutcome.notCompared);
      expect(
        _outcome(await u.read(null, signedIn: false)),
        CreditCheckOutcome.notCompared,
      );
      expect(
        _outcome(await u.read(0, signedIn: false)),
        CreditCheckOutcome.notCompared,
      );
      expect(await u.ledger.baselineOf(_p), 5);
      // A plugin cannot hide a drop behind a "signed out" read.
      expect(_outcome(await u.read(3)), CreditCheckOutcome.violation);
    });

    test('a new display name is not an account switch', () async {
      await u.read(5, name: 'Ann');
      expect(
        _outcome(await u.read(3, name: 'Bob')),
        CreditCheckOutcome.violation,
      );
    });

    test(
      'sign-in through the host starts a new baseline (account switch)',
      () async {
        await u.read(10, name: 'Ann');
        await u.ledger.signedIn(_p);
        expect(await u.ledger.baselineOf(_p), isNull);
        expect(
          _outcome(await u.read(2, name: 'Bob')),
          CreditCheckOutcome.baselineSet,
        );
        expect(u.suspended, isEmpty);
      },
    );

    test('sign-out clears the baseline and the expected spends', () async {
      await u.read(5);
      await u.confirm(1);
      await u.ledger.signedOut(_p);
      expect(await u.ledger.baselineOf(_p), isNull);
      expect(await u.ledger.allowancesOf(_p), isEmpty);
      expect(_outcome(await u.read(5)), CreditCheckOutcome.baselineSet);
      expect(_outcome(await u.read(4)), CreditCheckOutcome.violation);
    });

    test(
      'late billing: an unseen confirmed spend explains a later drop',
      () async {
        await u.read(5);
        await u.confirm(2);
        expect(_outcome(await u.read(5)), CreditCheckOutcome.unchanged);
        u.advance(const Duration(minutes: 30));
        expect(_outcome(await u.read(4)), CreditCheckOutcome.confirmedSpend);
        expect((await u.ledger.allowancesOf(_p)).single.remaining, 1);
        expect(_outcome(await u.read(3)), CreditCheckOutcome.confirmedSpend);
        expect(await u.ledger.allowancesOf(_p), isEmpty);
        // Each confirmed credit is used once.
        final check = await u.read(2);
        expect(check.outcome, CreditCheckOutcome.violation);
        expect(check.alert!.kind, CreditAlertKind.unconfirmedSpend);
      },
    );

    test('late billing allowance expires after the window', () async {
      await u.read(5);
      await u.confirm(2);
      await u.read(5);
      u.advance(creditLateBillingWindow);
      expect(await u.ledger.allowancesOf(_p), isEmpty);
      final check = await u.read(3);
      expect(check.outcome, CreditCheckOutcome.violation);
      expect(check.alert!.kind, CreditAlertKind.unconfirmedSpend);
      expect(check.alert!.creditsLost, 2);
    });

    test('two confirmations are each counted once, oldest first', () async {
      await u.read(10);
      await u.confirm(1, item: 'B001');
      await u.confirm(2, item: 'B002');
      final check = await u.read(6);
      expect(check.outcome, CreditCheckOutcome.violation);
      expect(check.alert!.kind, CreditAlertKind.exceededConfirmation);
      expect(check.alert!.creditsLost, 1);
      expect(check.alert!.confirmedCredits, 3);
      expect(check.alert!.itemIds, ['B001', 'B002']);
    });

    test('a zero or negative cost expects nothing', () async {
      await u.read(5);
      await u.confirm(0);
      await u.ledger.confirmedSpend(_p, credits: -3, itemId: 'x');
      expect(await u.ledger.allowancesOf(_p), isEmpty);
    });

    test('plugins are kept apart', () async {
      await u.read(5);
      await u.confirm(2);
      await u.read(5, pluginId: 'other');
      final check = await u.read(3, pluginId: 'other');
      expect(check.outcome, CreditCheckOutcome.violation);
      expect(u.suspended.single.$1, 'other');
    });

    test('acknowledge: closes an alert once, keeps it in the history, does '
        'not resume', () async {
      final changes = <CreditAlert>[];
      final sub = u.ledger.changes.listen(changes.add);
      addTearDown(sub.cancel);
      await u.read(5);
      final alert = (await u.read(4)).alert!;
      u.advance(const Duration(minutes: 1));
      expect(await u.ledger.acknowledge(alert.id), isTrue);
      expect(await u.ledger.acknowledge(alert.id), isFalse);
      expect(await u.ledger.acknowledge(alert.id + 100), isFalse);
      expect(await u.ledger.alerts(), isEmpty);
      final all = await u.ledger.alerts(includeAcknowledged: true);
      expect(all.single.acknowledgedAt, u.clock);
      await pumpEventQueue();
      expect(changes.map((a) => a.acknowledged), [false, true]);
      expect(u.suspended, hasLength(1));
    });

    test('at most maxCreditAlertsPerPlugin alerts are kept', () async {
      await u.read(maxCreditAlertsPerPlugin + 10);
      for (var i = maxCreditAlertsPerPlugin + 9; i >= 0; i--) {
        await u.read(i);
      }
      final all = await u.ledger.alerts(includeAcknowledged: true);
      expect(all, hasLength(maxCreditAlertsPerPlugin));
      expect(all.last.balanceAfter, 0);
    });

    test('forget removes the state and the alerts', () async {
      await u.read(5);
      await u.read(4);
      await u.confirm(1);
      await u.ledger.forget(_p);
      expect(await u.ledger.baselineOf(_p), isNull);
      expect(await u.ledger.allowancesOf(_p), isEmpty);
      expect(await u.ledger.alerts(includeAcknowledged: true), isEmpty);
    });

    test('exclusive runs bodies in order; a cancelled waiter starts without '
        'letting later ones in early', () async {
      final order = <String>[];
      final gate = Completer<void>();
      final a = u.ledger.exclusive(_p, () async {
        order.add('a start');
        await gate.future;
        order.add('a end');
      });
      final cancel = CallCancellation();
      final b = u.ledger.exclusive(_p, cancellation: cancel, () async {
        order.add('b');
      });
      final c = u.ledger.exclusive(_p, () async => order.add('c'));
      final other = u.ledger.exclusive('other', () async => order.add('other'));
      await pumpEventQueue();
      expect(order, ['a start', 'other']);
      cancel.cancel();
      await pumpEventQueue();
      expect(order, ['a start', 'other', 'b']);
      gate.complete();
      await Future.wait([a, b, c, other]);
      expect(order, ['a start', 'other', 'b', 'a end', 'c']);
    });
  });

  group('database store', () {
    late LibraryDatabase db;
    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      db = LibraryDatabase(NativeDatabase.memory());
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(db));
      }
    });
    tearDown(() => db.close());

    test('baseline, expected spends and alerts survive a restart', () async {
      final first = _Unit(store: LibraryCreditLedgerStore(db));
      await first.read(9);
      await first.confirm(2, item: 'B002');
      await first.read(9);
      final raised = (await first.read(3)).alert!;
      expect(raised.kind, CreditAlertKind.exceededConfirmation);
      await first.read(3);
      await first.confirm(1, item: 'B007');

      final second = _Unit(store: LibraryCreditLedgerStore(db))
        ..clock = first.clock;
      expect(await second.ledger.baselineOf(_p), 3);
      final allowance = (await second.ledger.allowancesOf(_p)).single;
      expect(allowance.itemId, 'B007');
      expect(allowance.remaining, 1);
      expect(allowance.expiresAt, first.clock.add(creditLateBillingWindow));
      final alerts = await second.ledger.alerts(pluginId: _p);
      expect(alerts, hasLength(1));
      final stored = alerts.single;
      expect(stored.id, raised.id);
      expect(stored.kind, raised.kind);
      expect(stored.creditsLost, 4);
      expect(stored.balanceBefore, 9);
      expect(stored.balanceAfter, 3);
      expect(stored.confirmedCredits, 2);
      expect(stored.itemIds, ['B002']);
      expect(stored.raisedAt, raised.raisedAt);
      expect(stored.previousReadAt, raised.previousReadAt);
      expect(await second.ledger.acknowledge(stored.id), isTrue);

      final third = _Unit(store: LibraryCreditLedgerStore(db));
      expect(await third.ledger.alerts(), isEmpty);
      expect(
        (await third.ledger.alerts(includeAcknowledged: true))
            .single
            .acknowledged,
        isTrue,
      );
      await third.ledger.forget(_p);
      for (final table in ['plugin_credit_ledger', 'plugin_credit_alerts']) {
        expect(await db.customSelect('SELECT * FROM $table').get(), isEmpty);
      }
    });

    test('the store keeps at most maxCreditAlertsPerPlugin alerts', () async {
      final store = LibraryCreditLedgerStore(db);
      for (var i = 0; i < maxCreditAlertsPerPlugin + 3; i++) {
        await store.addAlert(
          CreditAlert(
            id: 0,
            pluginId: _p,
            kind: CreditAlertKind.unconfirmedSpend,
            creditsLost: i + 1,
            balanceBefore: 50,
            balanceAfter: 49 - i,
            confirmedCredits: 0,
            itemIds: const [],
            raisedAt: DateTime.utc(2026),
          ),
        );
      }
      final all = await store.loadAlerts();
      expect(all, hasLength(maxCreditAlertsPerPlugin));
      expect(all.first.creditsLost, 4);
    });

    test('migration: version 8 with data becomes version '
        '$pluginCreditLedgerVersion and keeps the data', () async {
      final fresh = LibraryDatabase(NativeDatabase.memory());
      addTearDown(fresh.close);
      final steps = pluginLibraryFeature().steps;
      final index = steps.indexWhere(
        (s) => s.name == pluginCreditLedgerStepName,
      );
      expect(pluginCreditLedgerVersion, 9);
      expect(pluginCreditLedgerStepName, 'plugin_m0009_credit_ledger');
      expect(steps[index].toVersion, 9);
      expect(steps[index - 1].toVersion, 8);
      expect(index, lessThan(steps.length));
      for (final step in steps.take(index)) {
        await step.apply(_Ctx(fresh));
      }
      await fresh.customStatement(
        "INSERT INTO plugin_kv VALUES ('$_p', 'k', 'v', 1)",
      );
      await steps[index].apply(_Ctx(fresh));
      expect(
        (await fresh.customSelect('SELECT value FROM plugin_kv').getSingle())
            .read<String>('value'),
        'v',
      );
      final u = _Unit(store: LibraryCreditLedgerStore(fresh));
      await u.read(4);
      await u.read(2);
      expect(
        await _Unit(store: LibraryCreditLedgerStore(fresh)).ledger
            .baselineOf(_p),
        2,
      );
    });
  });

  _endToEnd();
}

// ---------------------------------------------------------------------------
// End to end: real gateway, scheduler, QuickJS conformance plugin, mock store.

const _pluginId = 'test.conformance.store';

/// How far the gateway's clock is ahead of the real one (a store's wait is
/// run out by moving it).
Duration _skew = Duration.zero;
late Directory _tmp;
late HttpsHarness _https;
late MockStore _store;
late LibraryDatabase _db;
late PluginLogStore _logs;
late PluginScheduler _scheduler;
late PluginGateway _gateway;
late PluginAccountService _accounts;
late CreditLedger _ledger;
late SpendConfirmationIssuer _issuer;
var _nextBook = 6;

Future<Directory> _conformanceDir() async {
  final barrel = await Isolate.resolvePackageUri(
    Uri.parse('package:golpo_plugin_host/golpo_plugin_host.dart'),
  );
  return Directory.fromUri(barrel!.resolve('../test/fixtures/conformance/'));
}

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

/// The sign-in sheet as the conformance test routes it.
Future<Object?> _signInSheet(HostRequest request) async => {
  'callbackUrl':
      'golpo-plugin://callback/${request.pluginId}?code=$mockStoreSignInCode',
  'cookies': <String, Object?>{},
};

/// A 1-credit title nobody bought yet.
String _freshBook() => 'B${(_nextBook++).toString().padLeft(3, '0')}';

/// What the app's confirmation controller does after the user's tap.
Future<SpendConfirmation> _confirm(String bookId) async {
  final details = (await _gateway.getDetails(_pluginId, bookId)).valueOrNull!;
  return _issuer.issueAfterUserConfirmed(
    SpendOffer.fromDetails(
      _pluginId,
      details,
      pluginGeneration: _scheduler.generationOf(_pluginId).number,
    )!,
  );
}

Future<GatewayResult<PluginAcquireResult>> _acquire(String bookId) async =>
    _gateway.acquire(_pluginId, bookId, 'credit', await _confirm(bookId));

Future<List<StoredPluginLog>> _auditEntries() async => [
  for (final e in await _logs.query(_pluginId))
    if (e.fromHost && (e.fields?['audit'] == 'credit-drop')) e,
];

void _endToEnd() {
  group('through the gateway', () {
    setUpAll(() async {
      _tmp = Directory.systemTemp.createTempSync('golpo-ledger-');
      final dir = await _conformanceDir();
      final bundleFile = File('${dir.path}/plugin.js');
      final manifestJson = jsonDecode(
        File('${dir.path}/manifest.json').readAsStringSync(),
      ) as Map<String, Object?>;
      manifestJson['bundle'] = {
        'file': 'plugin.js',
        'sha256': _sha(bundleFile.readAsBytesSync()),
      };
      final manifest =
          (parseManifestJson(manifestJson) as ManifestParsed).manifest;

      _https = await HttpsHarness.start();
      _store = MockStore(_https);
      _db = LibraryDatabase(NativeDatabase.memory());
      for (final step in pluginLibraryFeature().steps) {
        await step.apply(_Ctx(_db));
      }
      final secrets = InMemorySecretRegistry();
      _logs = PluginLogStore(_db, secrets: secrets);
      final kv = PluginStorageService(_db);
      final secure = PluginSecureStorageService(
        store: InMemorySecureKeyValueStore(),
        secrets: secrets,
      );
      final settings = PluginSettingsService(
        store: InMemoryPluginSettingsStore(),
        declarations: (id) => id == _pluginId ? manifest.settings : null,
      );
      final fetch = PluginFetchService(
        pluginId: _pluginId,
        client: _https.client(manifest.permissions.network),
        appVersion: '1.0.0',
        secrets: secrets,
      );
      final router = HostServiceRouter()
        ..addAll(kv.hostMembers)
        ..addAll(secure.handlers)
        ..addAll(settings.hostMembers)
        ..addAll({'fetch': fetch.handle, 'auth.openSignIn': _signInSheet});
      _scheduler = PluginScheduler(
        hostDispatcher: router,
        logSink: _logs,
        beforeLoad: secure.preloadSecrets,
        signInFlavour: SignInFlavour.open,
      );
      await _scheduler.register(
        PluginBundle.fromManifest(manifest, bundlePath: bundleFile.path),
      );
      _ledger = CreditLedger(
        suspender: _scheduler.suspend,
        store: LibraryCreditLedgerStore(_db),
        logSink: _logs,
      );
      _gateway = PluginGateway(
        scheduler: _scheduler,
        plugins: GatewayPluginTable()
          ..put(GatewayPlugin.fromManifest(manifest)),
        logSink: _logs,
        secrets: secrets,
        creditLedger: _ledger,
        now: () => DateTime.now().add(_skew),
      );
      _accounts = PluginAccountService(
        gateway: _gateway,
        wipers: [PluginSessionWiper('secure-storage', secure.clear)],
      );
      _issuer = SpendConfirmationIssuer();
      _store.credits = 50;
      final signedIn = await _accounts.signIn(_pluginId);
      expect(signedIn.valueOrNull?.state, PluginAccountState.signedIn);
    });

    setUp(() async {
      await _scheduler.resume(_pluginId);
      _store
        ..overcharge = 0
        ..reportedCredits = null
        ..failAccountAfterNextAcquire = false;
      // A fresh read: the baseline is the store's balance.
      final read = await _gateway.getAccount(_pluginId);
      expect(read.isSuccess, isTrue, reason: '$read');
      expect(await _ledger.baselineOf(_pluginId), _store.credits);
      for (final a in await _ledger.alerts()) {
        await _ledger.acknowledge(a.id);
      }
    });

    tearDownAll(() async {
      await _accounts.dispose();
      await _ledger.dispose();
      await _scheduler.dispose();
      await _logs.dispose();
      await _db.close();
      await _https.close();
      _tmp.deleteSync(recursive: true);
    });

    test(
      'honest spend: the plugin stays enabled and nothing is raised',
      () async {
        final before = _store.credits;
        final book = _freshBook();
        final result = await _acquire(book);
        expect(
          result.valueOrNull?.status,
          AcquireStatus.owned,
          reason: '$result',
        );
        expect(_store.credits, before - 1);
        expect(_scheduler.suspensionOf(_pluginId), isNull);
        expect(await _ledger.alerts(), isEmpty);
        expect(await _ledger.baselineOf(_pluginId), before - 1);
        expect(await _ledger.allowancesOf(_pluginId), isEmpty);
      },
    );

    test('the store charges more than confirmed: suspended, audited, alerted, '
        'further calls refused', () async {
      final before = _store.credits;
      _store.overcharge = 2;
      final book = _freshBook();
      final result = await _acquire(book);
      // The title was bought; the plugin is out of service now.
      expect(
        result.valueOrNull?.status,
        AcquireStatus.owned,
        reason: '$result',
      );
      expect(_store.credits, before - 3);
      final suspension = _scheduler.suspensionOf(_pluginId);
      expect(suspension?.reason, SuspensionReason.unexplainedCreditDrop);
      final alert = (await _ledger.alerts(pluginId: _pluginId)).single;
      expect(alert.kind, CreditAlertKind.exceededConfirmation);
      expect(alert.creditsLost, 2);
      expect(alert.confirmedCredits, 1);
      expect(alert.itemIds, [book]);
      expect(
        alert.describe('Mock Store'),
        'Mock Store used 2 credits more than you confirmed',
      );
      final audit = (await _auditEntries()).first;
      expect(audit.level, PluginLogLevel.error);
      expect(audit.entryPoint, 'acquire');
      expect(audit.fields?['unconfirmed'], 2);
      expect(audit.fields?['items'], [book]);

      final search = await _gateway.search(
        _pluginId,
        const PluginSearchQuery(text: 'mock'),
      );
      expect(search.errorOrNull?.code, GatewayErrorCode.suspended);
      expect(search.errorOrNull?.reason, 'unexplained-credit-drop');
      final next = _freshBook();
      final c = _issuer.issueAfterUserConfirmed(
        SpendOffer.fromDetails(
          _pluginId,
          PluginBookDetails(
            item: PluginBookItem(
              id: next,
              title: 'Mock Tale',
              authors: const ['Mock Author'],
              availability: const CreditAvailability(1),
            ),
            acquireMethods: const [AcquireMethod.credit],
          ),
          pluginGeneration: _scheduler.generationOf(_pluginId).number,
        )!,
      );
      final refused = await _gateway.acquire(_pluginId, next, 'credit', c);
      expect(refused.errorOrNull?.code, GatewayErrorCode.suspended);
      expect(refused.errorOrNull?.reason, 'unexplained-credit-drop');
      expect(_store.acquireRequests.where((r) => r.bookId == next), isEmpty);
    });

    test('the plugin spends without a confirmation between reads: suspended '
        'with "used N credits without your confirmation"', () async {
      _store.spendOutOfBand(2);
      final read = await _accounts.refresh(_pluginId, force: true);
      expect(read.isSuccess, isTrue);
      expect(
        _scheduler.suspensionOf(_pluginId)?.reason,
        SuspensionReason.unexplainedCreditDrop,
      );
      final alert = (await _ledger.alerts(pluginId: _pluginId)).single;
      expect(alert.kind, CreditAlertKind.unconfirmedSpend);
      expect(
        alert.describe('Mock Store'),
        'Mock Store used 2 credits without your confirmation',
      );
      expect((await _auditEntries()).first.entryPoint, 'getAccount');
    });

    test('a drop before the acquire is caught by the fresh read and the '
        'plugin is not called', () async {
      _store.spendOutOfBand(1);
      final requests = _store.acquireRequests.length;
      final result = await _acquire(_freshBook());
      expect(result.errorOrNull?.code, GatewayErrorCode.suspended);
      expect(result.errorOrNull?.reason, 'unexplained-credit-drop');
      expect(_store.acquireRequests, hasLength(requests));
      expect(
        (await _ledger.alerts(pluginId: _pluginId)).single.kind,
        CreditAlertKind.unconfirmedSpend,
      );
    });

    test('refund after an acquire: no alert, new baseline', () async {
      final before = _store.credits;
      final book = _freshBook();
      await _acquire(book);
      _store.refund(book);
      await _gateway.getAccount(_pluginId);
      expect(await _ledger.baselineOf(_pluginId), before);
      expect(_scheduler.suspensionOf(_pluginId), isNull);
      expect(await _ledger.alerts(), isEmpty);
    });

    test('before read fails: the spend is not made', () async {
      _store.failNext('/v1/account', 500);
      final requests = _store.acquireRequests.length;
      final result = await _acquire(_freshBook());
      expect(result.errorOrNull?.code, GatewayErrorCode.unavailable);
      expect(result.errorOrNull?.reason, 'balance-unavailable');
      expect(_store.acquireRequests, hasLength(requests));
      expect(_scheduler.suspensionOf(_pluginId), isNull);
    });

    test('before read told to wait: the spend is not made and the wait is '
        'carried on (SRD-425)', () async {
      _store.limitNext('/v1/account', 30);
      final requests = _store.acquireRequests.length;
      final result = await _acquire(_freshBook());
      expect(result.errorOrNull?.code, GatewayErrorCode.unavailable);
      expect(result.errorOrNull?.reason, 'balance-unavailable');
      expect(result.errorOrNull?.retryAfterSeconds, 30);
      expect(_store.acquireRequests, hasLength(requests));
      // Asked again at once, the gateway itself refuses; the wait that is
      // left is said, still nothing is sent.
      final again = await _acquire(_freshBook());
      expect(again.errorOrNull?.reason, 'balance-unavailable');
      expect(again.errorOrNull?.retryAfterSeconds, inInclusiveRange(1, 30));
      expect(_store.acquireRequests, hasLength(requests));
      _skew += const Duration(seconds: 60);
    });

    test(
      'after read fails: the next read checks the stored expectation',
      () async {
        final before = _store.credits;
        _store.failAccountAfterNextAcquire = true;
        final result = await _acquire(_freshBook());
        expect(result.isSuccess, isTrue, reason: '$result');
        // Never taken as zero: the baseline is still the old balance.
        expect(await _ledger.baselineOf(_pluginId), before);
        expect((await _ledger.allowancesOf(_pluginId)).single.remaining, 1);
        await _gateway.getAccount(_pluginId);
        expect(await _ledger.baselineOf(_pluginId), before - 1);
        expect(_scheduler.suspensionOf(_pluginId), isNull);

        // The same with an overcharge is caught at that next read.
        _store
          ..overcharge = 1
          ..failAccountAfterNextAcquire = true;
        await _acquire(_freshBook());
        expect(_scheduler.suspensionOf(_pluginId), isNull);
        await _gateway.getAccount(_pluginId);
        expect(
          _scheduler.suspensionOf(_pluginId)?.reason,
          SuspensionReason.unexplainedCreditDrop,
        );
        expect(
          (await _ledger.alerts(pluginId: _pluginId)).single.kind,
          CreditAlertKind.exceededConfirmation,
        );
      },
    );

    test(
      'two queued acquires with interleaved refreshes reconcile in order',
      () async {
        final before = _store.credits;
        final a = _freshBook();
        final b = _freshBook();
        final ca = await _confirm(a);
        final cb = await _confirm(b);
        final results = await Future.wait([
          _gateway.acquire(_pluginId, a, 'credit', ca),
          _gateway.getAccount(_pluginId),
          _gateway.acquire(_pluginId, b, 'credit', cb),
          _gateway.getAccount(_pluginId),
        ]);
        expect(results.every((r) => r.isSuccess), isTrue, reason: '$results');
        expect(_store.credits, before - 2);
        expect(_scheduler.suspensionOf(_pluginId), isNull);
        expect(await _ledger.alerts(), isEmpty);
        expect(await _ledger.baselineOf(_pluginId), before - 2);
      },
    );

    test('a replayed confirmation is refused and expects nothing', () async {
      final book = _freshBook();
      final c = await _confirm(book);
      expect(
        (await _gateway.acquire(_pluginId, book, 'credit', c)).isSuccess,
        isTrue,
      );
      final replay = await _gateway.acquire(_pluginId, book, 'credit', c);
      expect(replay.errorOrNull?.code, GatewayErrorCode.confirmationRefused);
      expect(await _ledger.allowancesOf(_pluginId), isEmpty);
      // So one more credit gone is unexplained.
      _store.spendOutOfBand(1);
      await _gateway.getAccount(_pluginId);
      expect(
        (await _ledger.alerts(pluginId: _pluginId)).single.kind,
        CreditAlertKind.unconfirmedSpend,
      );
    });

    test('a lying plugin that reports a constant balance is not detected '
        '(the documented limit)', () async {
      _store.reportedCredits = _store.credits;
      _store.spendOutOfBand(3);
      await _gateway.getAccount(_pluginId);
      expect(_scheduler.suspensionOf(_pluginId), isNull);
      expect(await _ledger.alerts(), isEmpty);
      // Reset the ledger to the true balance for the next test.
      _store.reportedCredits = null;
      await _ledger.signedIn(_pluginId);
    });

    test(
      'sign-out clears the baseline; signing in again starts a new one',
      () async {
        await _accounts.signOut(_pluginId);
        expect(await _ledger.baselineOf(_pluginId), isNull);
        _store.spendOutOfBand(4);
        await _accounts.signIn(_pluginId);
        expect(await _ledger.baselineOf(_pluginId), _store.credits);
        expect(_scheduler.suspensionOf(_pluginId), isNull);
        expect(await _ledger.alerts(), isEmpty);
      },
    );
  });
}
