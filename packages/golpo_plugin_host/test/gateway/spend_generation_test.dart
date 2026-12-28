// "Confirmation bound to the plugin version and the account" (task 4.6 of
// add-search-and-downloads; book-acquisition spec), with the real controller,
// port, gateway, credit ledger, scheduler and QuickJS sandbox: a plugin that
// was updated, or whose account changed, since the sheet's facts were read
// never sees the spend, wherever the spend is at that moment.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _id = 'test.generation.store';
const _caps = {PluginCapability.search, PluginCapability.account};

/// A store that remembers which version and account each spend charged. A
/// search is the test's remote control: `as:B` changes the account behind the
/// host's back, `end` ends the session, `slow` waits for the host.
String _js(String version) =>
    '''
var spends = [], who = 'A', next = 'B', ended = false, failSignIn = false;
var hold = false;
async function search(q) {
  if (q.text === 'slow') { await host.fetch('https://example.org/slow'); }
  if (q.text.indexOf('as:') === 0) { who = q.text.slice(3); ended = false; }
  if (q.text === 'next is poor') { next = 'poor'; }
  if (q.text === 'end') { ended = true; }
  if (q.text === 'hold the spend') { hold = true; }
  if (q.text === 'fail sign-in') { failSignIn = true; }
  return { items: spends.map(function (s, i) {
    return { id: 'c' + i, title: s, authors: ['x'], availability: 'free' };
  }) };
}
async function getDetails(id) {
  return { id: id, title: 'Dracula', authors: ['B'],
    availability: { credits: 1 }, acquireMethods: ['credit'] };
}
async function signIn() {
  who = next; ended = false;
  if (failSignIn) { throw host.PluginError('network', 'lost the answer'); }
}
async function signOut() { who = 'nobody'; }
async function getAccount() {
  if (ended) { throw host.PluginError('auth-required', 'expired'); }
  var out = { signedIn: true, creditBalance: { A: 3, B: 9, poor: 1 }[who] || 5 };
  if (who !== 'nameless') { out.displayName = who; }
  return out;
}
async function acquire(id) {
  spends.push('$version ' + who);
  if (hold) {
    try { await host.fetch('https://example.org/slow'); } catch (e) {}
  }
  return { status: 'owned' };
}
''';

/// Answers `host.fetch` when the test says so.
final class _Slow implements HostDispatcher {
  final asked = Completer<void>();
  final answer = Completer<void>();

  @override
  Future<Object?> dispatch(HostRequest request) async {
    if (!asked.isCompleted) asked.complete();
    await answer.future;
    throw const HostCallError('network', 'done waiting');
  }
}

/// Runs [onAllowance] once a spend is written down as expected: the last
/// moment before the call is handed over.
final class _Store implements CreditLedgerStore {
  final _inner = InMemoryCreditLedgerStore();
  void Function()? onAllowance;

  @override
  Future<void> save(CreditLedgerRecord record) async {
    await _inner.save(record);
    if (record.allowances.isEmpty) return;
    onAllowance?.call();
    onAllowance = null;
  }

  @override
  Future<CreditLedgerRecord?> load(String id) => _inner.load(id);
  @override
  Future<List<CreditAlert>> loadAlerts() => _inner.loadAlerts();
  @override
  Future<int> addAlert(CreditAlert alert) => _inner.addAlert(alert);
  @override
  Future<void> acknowledge(int id, DateTime at) => _inner.acknowledge(id, at);
  @override
  Future<void> deleteForPlugin(String id) => _inner.deleteForPlugin(id);
}

void main() {
  late Directory dir;
  late _Slow slow;
  late PluginScheduler scheduler;
  late _Store store;
  late CreditLedger ledger;
  late PluginGateway gateway;
  late GatewayPluginTable table;
  late PluginAccountService accounts;
  late InMemoryAcquisitionAuditStore audit;
  Completer<void>? loading;

  PluginBundle bundle(String version) {
    final f = File('${dir.path}/$version.js')..writeAsStringSync(_js(version));
    return PluginBundle(
      pluginId: _id,
      capabilities: _caps,
      bundlePath: f.path,
      sha256: hexOf(const DartSha256().hashSync(f.readAsBytesSync()).bytes),
      networkDomains: const ['example.org'],
    );
  }

  GatewayPlugin entry({bool enabled = true}) => GatewayPlugin(
    pluginId: _id,
    capabilities: _caps,
    allowlist: DomainAllowlist.parse(const ['example.org']),
    enabled: enabled,
  );

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('golpo-generation-');
    slow = _Slow();
    loading = null;
    scheduler = PluginScheduler(
      signInFlavour: SignInFlavour.open,
      hostDispatcher: slow,
      beforeLoad: (_) async => loading?.future,
    );
    store = _Store();
    ledger = CreditLedger(suspender: scheduler.suspend, store: store);
    gateway = PluginGateway(
      scheduler: scheduler,
      creditLedger: ledger,
      plugins: table = GatewayPluginTable()..put(entry()),
    );
    accounts = PluginAccountService(gateway: gateway);
    await scheduler.register(bundle('v1'));
  });
  tearDown(() async {
    await scheduler.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<List<String>> search(String text) async => [
    for (final i
        in (await gateway.search(
              _id,
              PluginSearchQuery(text: text),
            )).valueOrNull?.items ??
            const <PluginBookItem>[])
      i.title,
  ];
  Future<List<String>> spends() => search('spends');

  /// The book page, with details and account from the plugin.
  Future<AcquisitionController> open() async {
    final clock = FakeClock(DateTime.utc(2026, 12, 27, 12));
    final port = GatewayAcquirePort(
      gateway,
      SpendConfirmationIssuer(now: clock.now),
    );
    var ids = 0;
    audit = InMemoryAcquisitionAuditStore(
      redact: (_, t) => t,
      newId: () => 'a${++ids}',
      clock: clock.now,
    );
    final entitlement = FakeEntitlementPort.answering(
      const EntitlementVerified(),
    );
    final page = AcquisitionController(
      title: const PluginTitle(
        pluginId: _id,
        pluginName: 'Store',
        sourceId: 'd1',
      ),
      header: const AcquisitionHeader(title: 'Dracula'),
      details: FakeDetailsPort(
        (t, _) async => AcquisitionDetails.fromPlugin(
          (await gateway.getDetails(_id, t.sourceId)).valueOrNull!,
        ),
      ),
      account: FakeAccountPort((_, _) async {
        final read = await gateway.getAccount(_id);
        final account = read.valueOrNull;
        if (account == null) {
          throw AcquisitionCallError(read.errorOrNull!.code.wireName);
        }
        return AccountSnapshot(
          account: AcquisitionAccount.signedIn(balance: account.creditBalance),
          updatedAt: clock.now(),
        );
      }),
      library: FakeLibraryLookup(),
      connectivity: FakeConnectivity(),
      clock: clock,
      audit: audit,
      acquirer: port,
      entitlement: entitlement,
      generations: port,
      pending: PendingAcquisitions(
        entitlement: entitlement,
        connectivity: FakeConnectivity(),
        clock: clock,
        audit: audit,
      ),
      signIn: FakeSignInPort(),
    );
    addTearDown(page.dispose);
    await page.load();
    return page;
  }

  Future<AcquisitionController> openSheet() async {
    final page = await open();
    expect(await page.tapPrimaryAction(), ActionGate.confirm);
    return page;
  }

  /// Nothing was charged, nothing is recorded or expected as spent, the
  /// plugin is not blamed, and the page asks for a new confirmation.
  Future<void> expectNothingSpent(AcquisitionController page) async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    // First: a suspended plugin would answer the next question with nothing.
    expect(scheduler.suspensionOf(_id), isNull);
    expect(await spends(), isEmpty);
    expect(await ledger.allowancesOf(_id), isEmpty);
    for (final a in await audit.list()) {
      expect(
        a.outcome,
        anyOf(AcquisitionOutcome.failed, AcquisitionOutcome.cancelled),
      );
    }
    expect(page.state, isNot(isA<AcquisitionConfirming>()));
  }

  final changes =
      <String, ({String? first, bool signIn, Future<void> Function() change})>{
        'an update': (
          first: null,
          signIn: false,
          change: () => scheduler.replace(bundle('v2')),
        ),
        'a sign-in': (
          first: null,
          signIn: true,
          change: () => accounts.signIn(_id),
        ),
        // Its lower balance must not look like credits the plugin took.
        'a sign-in to an account with fewer credits': (
          first: 'next is poor',
          signIn: true,
          change: () => accounts.signIn(_id),
        ),
        'a sign-in that failed after it changed the session': (
          first: 'fail sign-in',
          signIn: true,
          change: () => accounts.signIn(_id),
        ),
        'a sign-out': (
          first: null,
          signIn: false,
          change: () => accounts.signOut(_id),
        ),
        'a removal and a new install': (
          first: null,
          signIn: false,
          change: () async {
            await scheduler.remove(_id);
            await scheduler.register(bundle('v2'));
          },
        ),
      };

  for (final MapEntry(key: what, value: (:first, :signIn, :change))
      in changes.entries) {
    Future<AcquisitionController> sheet() async {
      if (first != null) await search(first);
      return openSheet();
    }

    test('$what between the sheet and Confirm', () async {
      final page = await sheet();
      await change();
      // The very next step, before the page could hear of it.
      expect(await page.confirm(), isNull);
      await expectNothingSpent(page);
    });

    test('$what between Confirm and the spend', () async {
      final page = await sheet();
      final approval = (await page.confirm())!;
      await change();
      await page.acquire(approval);
      await expectNothingSpent(page);
    });

    test('$what asked for while the spend waits behind another call', () async {
      final page = await sheet();
      final approval = (await page.confirm())!;
      final busy = search('slow');
      await slow.asked.future;
      final spending = page.acquire(approval);
      await pumpEventQueue();
      final changing = change();
      await pumpEventQueue();
      slow.answer.complete();
      await Future.wait([busy, spending, changing]);
      if (signIn) {
        // It waits for the spend, which charges the account confirmed.
        expect(await spends(), ['v1 A']);
      } else {
        await expectNothingSpent(page);
      }
    });

    test('$what already waiting when the spend is asked for', () async {
      final page = await sheet();
      final approval = (await page.confirm())!;
      final busy = search('slow');
      await slow.asked.future;
      final changing = change();
      await pumpEventQueue(); // It is in the queue now.
      final spending = page.acquire(approval);
      await pumpEventQueue();
      slow.answer.complete();
      await Future.wait([busy, spending, changing]);
      await expectNothingSpent(page);
    });
  }

  test('the new confirmation, of the new version, is good', () async {
    final page = await openSheet();
    await scheduler.replace(bundle('v2'));
    expect(await page.confirm(), isNull);
    while ((page.state as AcquisitionReady).accountRefreshing) {
      await page.changes.first;
    }
    expect(
      (page.state as AcquisitionReady).notice,
      'Nothing was spent: Store was updated. Confirm again.',
    );
    expect(await page.tapPrimaryAction(), ActionGate.confirm);
    await page.acquire((await page.confirm())!);
    expect(await spends(), ['v2 A']);
  });

  test('an update after the spend was written down as expected: it is taken '
      'back', () async {
    final page = await openSheet();
    final approval = (await page.confirm())!;
    var written = false;
    store.onAllowance = () {
      written = true;
      unawaited(scheduler.replace(bundle('v2')));
    };
    await page.acquire(approval);
    expect(written, isTrue);
    await expectNothingSpent(page);
  });

  test('an update while the plugin loads for the spend', () async {
    final confirmation = SpendConfirmationIssuer().issueAfterUserConfirmed(
      SpendOffer.fromDetails(
        _id,
        const PluginBookDetails(
          item: PluginBookItem(
            id: 'd1',
            title: 'Dracula',
            authors: ['B'],
            availability: CreditAvailability(1),
          ),
          acquireMethods: [AcquireMethod.credit],
        ),
        pluginGeneration: scheduler.generationOf(_id).number,
      )!,
    );
    loading = Completer<void>();
    final spending = PluginGateway(
      scheduler: scheduler,
      plugins: gateway.plugins,
    ).acquire(_id, 'd1', 'credit', confirmation);
    await pumpEventQueue();
    final updating = scheduler.replace(bundle('v2'));
    loading!.complete();
    final error = (await spending).errorOrNull!;
    expect(error.code, GatewayErrorCode.confirmationRefused);
    expect(error.reason, 'plugin-updated');
    await updating;
    expect(await spends(), isEmpty);
  });

  // Task 4.9: once the plugin has the call, the credit may be spent, so the
  // host never says that nothing was sent.
  group('while the plugin spends', () {
    /// Starts a spend that the plugin has charged and not answered yet.
    Future<(AcquisitionController, Future<void>)> spending() async {
      await search('hold the spend');
      final page = await openSheet();
      final done = page.acquire((await page.confirm())!);
      await slow.asked.future;
      return (page, done);
    }

    // In the order of `PluginStateService` and `PluginRemover`.
    Future<void> turnOff() {
      table.put(entry(enabled: false));
      return scheduler.remove(_id);
    }

    Future<void> remove() {
      table.remove(_id);
      return scheduler.remove(_id);
    }

    for (final (what, change, code) in [
      ('a removal', remove, 'not-installed'),
      ('a turning-off', turnOff, 'disabled'),
      (
        'a pause',
        () => scheduler.suspend(_id, SuspensionReason.unexplainedCreditDrop),
        'suspended',
      ),
      ('the app closing', () => scheduler.dispose(), 'unavailable'),
    ]) {
      test('$what: recorded as unknown, and said so', () async {
        final (page, done) = await spending();
        await change();
        await done;
        final attempt = (await audit.list()).single;
        expect(attempt.outcome, AcquisitionOutcome.unknown);
        expect(attempt.errorCode, code);
        expect(page.state, isA<AcquisitionUncertain>());
        // A drop seen later is the spend the user confirmed.
        expect(await ledger.allowancesOf(_id), hasLength(1));
      });
    }

    test('turned on again: the next sheet warns of a second charge', () async {
      final (page, done) = await spending();
      await turnOff();
      await done;
      await scheduler.register(bundle('v1'));
      table.put(entry());
      await page.retry();
      final sheet = (page.state as AcquisitionConfirming).sheet;
      expect(sheet.warning, ConfirmationStrings.duplicateRisk);
    });

    test('an update waits for the answer, which counts', () async {
      final (page, done) = await spending();
      final updating = scheduler.replace(bundle('v2'));
      await pumpEventQueue();
      expect(page.state, isA<AcquisitionAcquiring>());
      slow.answer.complete();
      await Future.wait([done, updating]);
      expect((await audit.list()).single.outcome, AcquisitionOutcome.completed);
    });

    test('an update, then a removal: unknown', () async {
      final (_, done) = await spending();
      final updating = scheduler.replace(bundle('v2'));
      await pumpEventQueue();
      await remove();
      await Future.wait([done, updating]);
      expect((await audit.list()).single.outcome, AcquisitionOutcome.unknown);
    });

    for (final (what, change, code) in [
      ('a removal', remove, 'not-installed'),
      ('a turning-off', turnOff, 'disabled'),
    ]) {
      test('$what before the plugin has the call: nothing was sent', () async {
        final page = await openSheet();
        final approval = (await page.confirm())!;
        // The balance read before the spend loads nothing: the plugin is
        // loaded. Unload it, so that the spend itself waits for the load.
        store.onAllowance = () {
          loading = Completer<void>();
          unawaited(scheduler.unloadIfIdle(_id));
        };
        final done = page.acquire(approval);
        while (loading == null) {
          await pumpEventQueue();
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final changing = change();
        loading!.complete();
        await Future.wait([done, changing]);
        final attempt = (await audit.list()).single;
        expect(attempt.outcome, AcquisitionOutcome.failed);
        expect(attempt.errorCode, code);
      });
    }
  });

  group('without a sign-in through the host', () {
    test('a session renewed for the same account spends', () async {
      final page = await openSheet();
      final approval = (await page.confirm())!;
      await search('end');
      expect(
        (await gateway.getAccount(_id)).errorOrNull?.code,
        GatewayErrorCode.authRequired,
      );
      await search('as:A');
      await page.acquire(approval);
      expect(await spends(), ['v1 A']);
    });

    test('another account name: refused before the plugin is '
        'called', () async {
      final page = await openSheet();
      final approval = (await page.confirm())!;
      await search('as:B');
      await page.acquire(approval);
      await expectNothingSpent(page);
    });

    test('an ended session that comes back without a name cannot be told '
        'apart: refused', () async {
      await search('as:nameless');
      final page = await openSheet();
      final approval = (await page.confirm())!;
      await search('end');
      await gateway.getAccount(_id);
      await search('as:nameless');
      await page.acquire(approval);
      await expectNothingSpent(page);
    });

    test('a nameless account whose session never ended spends', () async {
      await search('as:nameless');
      final page = await openSheet();
      await page.acquire((await page.confirm())!);
      expect(await spends(), ['v1 nameless']);
    });
  });

  test('another plugin that changes voids nothing', () async {
    final page = await openSheet();
    scheduler.raiseGeneration('test.other', PluginGenerationCause.updated);
    await pumpEventQueue();
    await page.acquire((await page.confirm())!);
    expect(await spends(), ['v1 A']);
  });
}
