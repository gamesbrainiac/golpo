import 'dart:async';

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

const _title = PluginTitle(
  pluginId: 'test.account.credit',
  pluginName: 'Mock Store',
  sourceId: 'd1',
);
const _header = AcquisitionHeader(title: 'Dracula', authors: ['Bram Stoker']);
const _credit = AcquisitionDetails(methods: ['credit'], credits: 1);

AccountSnapshot _snapshot(int balance, DateTime at) => AccountSnapshot(
  account: AcquisitionAccount.signedIn(balance: balance),
  updatedAt: at,
);

final class _World {
  _World({
    DetailsPort? details,
    AccountPort? account,
    bool online = true,
    Set<String>? library,
  }) : clock = FakeClock(DateTime.utc(2026, 3, 5, 12)) {
    connectivity = FakeConnectivity(isOnline: online);
    this.details = details is FakeDetailsPort
        ? details
        : FakeDetailsPort.returning(_credit);
    this.account = account is FakeAccountPort
        ? account
        : FakeAccountPort.returning(_snapshot(3, clock.now()));
    final store = InMemoryAcquisitionAuditStore(
      redact: (_, text) => text,
      newId: () => 'attempt',
    );
    controller = AcquisitionController(
      generations: FakePluginGenerations(),
      title: _title,
      header: _header,
      details: this.details,
      account: this.account,
      library: FakeLibraryLookup(library),
      connectivity: connectivity,
      clock: clock,
      audit: store,
      acquirer: FakeAcquirePort.answering(
        const AcquireAccepted(pending: false),
      ),
      entitlement: FakeEntitlementPort.answering(const EntitlementVerified()),
      pending: PendingAcquisitions(
        entitlement: FakeEntitlementPort.answering(const EntitlementVerified()),
        connectivity: connectivity,
        clock: clock,
        audit: store,
      ),
      signIn: FakeSignInPort(),
    );
    addTearDown(controller.dispose);
  }

  final FakeClock clock;
  late final FakeConnectivity connectivity;
  late final FakeDetailsPort details;
  late final FakeAccountPort account;
  late final AcquisitionController controller;
}

AcquisitionReady _ready(AcquisitionController c) => c.state as AcquisitionReady;

void main() {
  group('states', () {
    test('starts loading, then ready with the decision', () async {
      final w = _World();
      expect(w.controller.state, isA<AcquisitionLoading>());
      final seen = <String>[];
      w.controller.changes.listen((s) => seen.add(s.name));
      await w.controller.load();
      expect(w.controller.state, isA<AcquisitionReady>());
      expect(_ready(w.controller).decision.action, isA<UseCreditsAction>());
      expect(_ready(w.controller).balanceLabel, '3 credits');
      expect(w.controller.header.title, 'Dracula');
      await pumpEventQueue();
      expect(seen, ['loading', 'ready']);
    });

    test('details and account are requested concurrently', () async {
      final detailsGate = Completer<AcquisitionDetails>();
      final w = _World(details: FakeDetailsPort((_, _) => detailsGate.future));
      final done = w.controller.load();
      await pumpEventQueue();
      expect(w.details.calls, 1);
      expect(w.account.calls, 1);
      detailsGate.complete(_credit);
      await done;
      expect(w.controller.state, isA<AcquisitionReady>());
    });

    test('a library title offers Play', () async {
      final w = _World(library: {'d1'});
      await w.controller.load();
      expect(_ready(w.controller).decision.action, isA<PlayAction>());
      expect(await w.controller.tapPrimaryAction(), ActionGate.play);
    });

    test('not-found is terminal: no retry and no action', () async {
      final w = _World(
        details: FakeDetailsPort.failing(
          const AcquisitionCallError('not-entitled', reason: 'not-found'),
        ),
      );
      await w.controller.load();
      expect(w.controller.state, isA<AcquisitionNotFound>());
      expect(w.controller.state.message, 'This title is no longer available');
      expect(w.controller.state.canRetry, isFalse);
      await w.controller.retry();
      expect(w.details.calls, 1);
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
    });

    test('offline makes no call and retries when back online', () async {
      final w = _World(online: false);
      await w.controller.load();
      expect(w.controller.state, isA<AcquisitionOffline>());
      expect(
        w.controller.state.message,
        'Connect to see details and get this book',
      );
      expect(w.controller.state.canRetry, isTrue);
      expect(w.details.calls + w.account.calls, 0);
      await w.controller.retry();
      expect(w.controller.state, isA<AcquisitionOffline>());
      expect(w.details.calls, 0);

      w.connectivity.isOnline = true;
      await w.controller.retry();
      expect(w.controller.state, isA<AcquisitionReady>());
      expect(w.details.calls, 1);
    });
  });

  group('error mapping', () {
    final cases =
        <String, (AcquisitionCallError, AcquisitionFailureReason, bool)>{
          'network': (
            const AcquisitionCallError('network'),
            AcquisitionFailureReason.network,
            true,
          ),
          'timeout': (
            const AcquisitionCallError('plugin-fault', reason: 'timeout'),
            AcquisitionFailureReason.timeout,
            true,
          ),
          'rate-limited': (
            const AcquisitionCallError('rate-limited', retryAfterSeconds: 60),
            AcquisitionFailureReason.rateLimited,
            true,
          ),
          'not-entitled other reason': (
            const AcquisitionCallError('not-entitled', reason: 'region'),
            AcquisitionFailureReason.notEntitled,
            false,
          ),
          'invalid response': (
            const AcquisitionCallError(
              'plugin-fault',
              reason: 'invalid-output',
            ),
            AcquisitionFailureReason.pluginFault,
            true,
          ),
          'unknown code': (
            const AcquisitionCallError('brand-new-code'),
            AcquisitionFailureReason.unknown,
            true,
          ),
        };
    for (final entry in cases.entries) {
      test(entry.key, () async {
        final (error, reason, retryable) = entry.value;
        final w = _World(details: FakeDetailsPort.failing(error));
        await w.controller.load();
        final state = w.controller.state as AcquisitionFailed;
        expect(state.failure.reason, reason);
        expect(state.canRetry, retryable);
        expect(w.controller.header.title, 'Dracula');
        expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      });
    }

    test(
      'auth-required on details is the signed-out state (SRD-208)',
      () async {
        final w = _World(
          details: FakeDetailsPort.failing(
            const AcquisitionCallError('auth-required'),
          ),
        );
        await w.controller.load();
        final state = w.controller.state as AcquisitionSignInRequired;
        expect(state.message, 'Sign in to Mock Store to continue');
        expect(state.actionLabel, 'Sign in');
        expect(state.canRetry, isFalse);
        expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      },
    );

    test('an unknown thrown object is a generic retryable failure', () async {
      final w = _World(details: FakeDetailsPort.failing(StateError('boom')));
      await w.controller.load();
      final state = w.controller.state as AcquisitionFailed;
      expect(state.failure.reason, AcquisitionFailureReason.unknown);
      expect(state.canRetry, isTrue);
      expect(state.message, AcquisitionStrings.generic);
    });

    test('messages never carry plugin text, secrets or prices', () {
      for (final e in [
        const AcquisitionCallError('network', reason: r'token=abc $9.99'),
        const AcquisitionCallError('plugin-fault', reason: 'secret-key'),
        const AcquisitionCallError('rate-limited', reason: r'price $5'),
        const AcquisitionCallError('not-entitled', reason: r'USD 3 sk-123'),
      ]) {
        final message = mapAcquisitionError(e).message;
        expect(message, isNot(contains('abc')));
        expect(message, isNot(contains('secret')));
        expect(message, isNot(contains('sk-123')));
        expect(message, isNot(contains(r'$')));
        expect(message, isNot(contains('USD')));
      }
    });

    test('an absurd retry-after hint is dropped', () {
      expect(
        mapAcquisitionError(
          const AcquisitionCallError('rate-limited', retryAfterSeconds: 999999),
        ).retryAfterSeconds,
        isNull,
      );
      expect(
        mapAcquisitionError(
          const AcquisitionCallError('rate-limited', retryAfterSeconds: 30),
        ).retryAfterSeconds,
        30,
      );
    });
  });

  group('retry', () {
    test('after a network failure only details are repeated', () async {
      var first = true;
      final w = _World(
        details: FakeDetailsPort((_, _) async {
          if (first) {
            first = false;
            throw const AcquisitionCallError('network');
          }
          return _credit;
        }),
      );
      await w.controller.load();
      expect(w.controller.state, isA<AcquisitionFailed>());
      expect(w.account.calls, 1);
      await w.controller.retry();
      expect(w.controller.state, isA<AcquisitionReady>());
      expect(w.details.calls, 2);
      expect(w.account.calls, 1, reason: 'the account had succeeded');
    });

    test('a non-retryable failure ignores retry', () async {
      final w = _World(
        details: FakeDetailsPort.failing(
          const AcquisitionCallError('auth-required'),
        ),
      );
      await w.controller.load();
      await w.controller.retry();
      expect(w.details.calls, 1);
    });
  });

  group('balance', () {
    final yesterday = DateTime.utc(2026, 3, 4, 9);

    test(
      'unavailable: shows the last known balance, offers no spend',
      () async {
        final w = _World(
          account: FakeAccountPort.failing(
            const AcquisitionCallError('network'),
            known: KnownBalance(credits: 2, updatedAt: yesterday),
          ),
        );
        await w.controller.load();
        final ready = _ready(w.controller);
        expect(ready.accountUnavailable, isTrue);
        expect(ready.balanceLabel, '2 credits, last updated yesterday');
        expect(ready.decision.action, isA<BalanceUnknownAction>());
        expect(ready.decision.action.spends, isFalse);
        expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      },
    );

    test('unavailable without a known balance reads unknown', () async {
      final w = _World(
        account: FakeAccountPort.failing(const AcquisitionCallError('network')),
      );
      await w.controller.load();
      expect(_ready(w.controller).balanceLabel, 'Balance unknown');
    });

    test(
      'refreshAccount alone recovers and does not refetch details',
      () async {
        final fail = FakeAccountPort.failing(
          const AcquisitionCallError('network'),
        );
        final w = _World(account: fail);
        await w.controller.load();
        expect(_ready(w.controller).accountUnavailable, isTrue);

        fail.handler = (_, _) async => _snapshot(2, w.clock.now());
        final done = w.controller.refreshAccount();
        expect(_ready(w.controller).accountRefreshing, isTrue);
        await done;
        final ready = _ready(w.controller);
        expect(ready.accountUnavailable, isFalse);
        expect(ready.accountRefreshing, isFalse);
        expect(ready.balanceLabel, '2 credits');
        expect(ready.decision.action, isA<UseCreditsAction>());
        expect(w.details.calls, 1);
        expect(w.account.calls, 2);
      },
    );

    test('retry after a failed balance repeats only the account', () async {
      final fail = FakeAccountPort.failing(
        const AcquisitionCallError('network'),
      );
      final w = _World(account: fail);
      await w.controller.load();
      fail.handler = (_, _) async => _snapshot(3, w.clock.now());
      await w.controller.retry();
      expect(_ready(w.controller).accountUnavailable, isFalse);
      expect(w.details.calls, 1);
    });

    test('refreshing while offline makes no call', () async {
      final w = _World();
      await w.controller.load();
      w.connectivity.isOnline = false;
      await w.controller.refreshAccount();
      expect(w.account.calls, 1);
      expect(_ready(w.controller).accountUnavailable, isTrue);
      expect(_ready(w.controller).decision.action.spends, isFalse);
    });

    test('auth-required on the account means signed out', () async {
      final w = _World(
        account: FakeAccountPort.failing(
          const AcquisitionCallError('auth-required'),
        ),
      );
      await w.controller.load();
      final ready = _ready(w.controller);
      expect(ready.accountUnavailable, isFalse);
      expect(ready.decision.action, isA<SignInAction>());
      expect(ready.balanceLabel, isNull);
    });

    test('a plugin without an account shows no balance', () async {
      final w = _World(
        account: FakeAccountPort.returning(
          AccountSnapshot(
            account: const AcquisitionAccount.none(),
            updatedAt: DateTime.utc(2026),
          ),
        ),
        details: FakeDetailsPort.returning(
          const AcquisitionDetails(methods: ['free']),
        ),
      );
      await w.controller.load();
      expect(_ready(w.controller).balanceLabel, isNull);
      expect(_ready(w.controller).decision.action, isA<DownloadFreeAction>());
    });

    test('the "when" words', () {
      final now = DateTime.utc(2026, 3, 5, 1);
      expect(
        AcquisitionStrings.when(DateTime.utc(2026, 3, 5, 23), now),
        'today',
      );
      expect(
        AcquisitionStrings.when(DateTime.utc(2026, 3, 4, 23), now),
        'yesterday',
      );
      expect(
        AcquisitionStrings.when(DateTime.utc(2026, 3, 1), now),
        '4 days ago',
      );
    });
  });

  group('offline guard for the action', () {
    test('offline tap starts nothing and keeps the state retryable', () async {
      final w = _World();
      await w.controller.load();
      w.connectivity.isOnline = false;
      expect(await w.controller.tapPrimaryAction(), ActionGate.offline);
      final ready = _ready(w.controller);
      expect(ready.message, 'You are offline');
      expect(w.details.calls, 1);
      expect(w.account.calls, 1);

      w.connectivity.isOnline = true;
      expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
      final confirming = w.controller.state as AcquisitionConfirming;
      expect(confirming.ready.message, isNull);
    });

    test('online tap on a spend action opens the confirmation', () async {
      final w = _World();
      await w.controller.load();
      expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
    });
  });

  group('stale responses and dispose', () {
    test('an earlier load answering late is discarded', () async {
      final slow = Completer<AcquisitionDetails>();
      var call = 0;
      final w = _World(
        details: FakeDetailsPort((_, _) {
          call++;
          return call == 1
              ? slow.future
              : Future.value(
                  const AcquisitionDetails(methods: ['credit'], credits: 2),
                );
        }),
      );
      final first = w.controller.load();
      await pumpEventQueue();
      final second = w.controller.load();
      await second;
      expect(w.details.tokens.first.isCancelled, isTrue);
      slow.complete(_credit);
      await first;
      expect(_ready(w.controller).decision.creditCost, 2);
    });

    test('a stale failure does not replace newer details', () async {
      final slow = Completer<AcquisitionDetails>();
      var call = 0;
      final w = _World(
        details: FakeDetailsPort((_, _) {
          call++;
          return call == 1 ? slow.future : Future.value(_credit);
        }),
      );
      final first = w.controller.load();
      await pumpEventQueue();
      await w.controller.load();
      slow.completeError(const AcquisitionCallError('network'));
      await first;
      expect(w.controller.state, isA<AcquisitionReady>());
    });

    test('dispose cancels the call and emits nothing more', () async {
      final gate = Completer<AcquisitionDetails>();
      final w = _World(details: FakeDetailsPort((_, _) => gate.future));
      final emitted = <AcquisitionState>[];
      w.controller.changes.listen(emitted.add);
      final done = w.controller.load();
      await pumpEventQueue();
      final before = emitted.length;
      w.controller.dispose();
      expect(w.details.tokens.single.isCancelled, isTrue);
      gate.complete(_credit);
      await done;
      await pumpEventQueue();
      expect(emitted.length, before);
      expect(w.controller.state, isA<AcquisitionLoading>());
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      await w.controller.load();
      expect(w.details.calls, 1);
    });
  });
}
