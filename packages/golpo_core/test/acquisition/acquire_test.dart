// The acquire step of the acquisition controller (task SRD-206 of
// add-search-and-downloads; book-acquisition spec, "Single-use confirmation
// token", "Entitlement and credit outcomes", "Uncertain outcome after
// confirmation"; design D6, D7): exactly one call per confirmation, the
// outcome table, entitlement verification through getDownload, the
// uncertain outcome with its account refresh and duplicate warning, and the
// audit row of every path.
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
const _s = Duration(seconds: 1);

const _owned = AcquireAccepted(pending: false);
const _timeout = AcquireNoAnswer('plugin-fault', reason: 'timeout');

final class _World {
  _World() : clock = FakeClock(DateTime.utc(2026, 3, 5, 12)) {
    connectivity = FakeConnectivity();
    details = FakeDetailsPort(
      (_, _) async => const AcquisitionDetails(
        title: 'Dracula',
        methods: ['credit'],
        credits: 1,
      ),
    );
    account = FakeAccountPort((_, _) async {
      accountCalls.add(clock.now());
      final error = accountError;
      if (error != null) throw error;
      return AccountSnapshot(
        account: AcquisitionAccount.signedIn(
          balance: port.calls.isEmpty ? balance : (balanceAfter ?? balance),
          ownsTitle: ownsAfter && port.calls.isNotEmpty,
        ),
        updatedAt: clock.now(),
      );
    });
    port = FakeAcquirePort((call) async {
      events.add('acquire');
      return answer(call);
    });
    entitlement = FakeEntitlementPort((t) async {
      events.add('getDownload');
      return entitled;
    });
    store = InMemoryAcquisitionAuditStore(
      redact: (_, text) => text.replaceAll('sk-SECRET', '[redacted]'),
      newId: () => 'attempt-${++_ids}',
      clock: clock.now,
    );
    controller = build();
  }

  final FakeClock clock;
  late final FakeConnectivity connectivity;
  late final FakeDetailsPort details;
  late final FakeAccountPort account;
  late final FakeAcquirePort port;
  late final FakeEntitlementPort entitlement;
  late AcquisitionAuditStore store;
  late final AcquisitionController controller;
  final events = <String>[];
  final accountCalls = <DateTime>[];
  var _ids = 0;
  var _tokens = 0;

  int balance = 3;
  int? balanceAfter;
  bool ownsAfter = false;
  Object? accountError;
  FutureOr<AcquireAnswer> Function(FakeAcquireCall call) answer = (_) => _owned;
  EntitlementAnswer entitled = const EntitlementVerified();

  /// Every acquire call answers [value].
  set answering(AcquireAnswer value) => answer = (_) => value;

  AcquisitionController build({PluginTitle title = _title}) {
    final c = AcquisitionController(
      generations: FakePluginGenerations(),
      title: title,
      header: _header,
      details: details,
      account: account,
      library: FakeLibraryLookup(),
      connectivity: connectivity,
      clock: clock,
      audit: _DelegatingStore(this),
      acquirer: port,
      entitlement: entitlement,
      pending: PendingAcquisitions(
        entitlement: entitlement,
        connectivity: connectivity,
        clock: clock,
        audit: _DelegatingStore(this),
      ),
      signIn: FakeSignInPort(),
      newToken: () => 'token-${++_tokens}',
    );
    addTearDown(c.dispose);
    return c;
  }

  /// Loads, taps "Use 1 credit" and confirms.
  Future<SpendApproval> confirmed([AcquisitionController? c]) async {
    final controller = c ?? this.controller;
    if (controller.state is AcquisitionLoading) await controller.load();
    expect(await controller.tapPrimaryAction(), ActionGate.confirm);
    return (await controller.confirm())!;
  }

  Future<AcquisitionState> spend() async =>
      controller.acquire(await confirmed());

  Future<List<AcquisitionAttempt>> rows() => store.list();

  Future<AcquisitionAttempt> row() async => (await rows()).single;

  AcquisitionState get state => controller.state;
}

/// Forwards to the world's current store, so a test can swap in a failing
/// one after the attempt was started.
final class _DelegatingStore extends AcquisitionAuditStore {
  _DelegatingStore(this.w);
  final _World w;

  @override
  Future<AcquisitionAttempt> start({
    required String pluginId,
    required String pluginName,
    required String sourceId,
    required String title,
    required int creditCost,
    String method = 'credit',
  }) => w.store.start(
    pluginId: pluginId,
    pluginName: pluginName,
    sourceId: sourceId,
    title: title,
    creditCost: creditCost,
    method: method,
  );

  @override
  Future<AcquisitionAttempt> resolve(
    String attemptId,
    AcquisitionOutcome outcome, {
    String? errorCode,
    String? errorMessage,
    String? libraryBookId,
  }) => w.store.resolve(
    attemptId,
    outcome,
    errorCode: errorCode,
    errorMessage: errorMessage,
    libraryBookId: libraryBookId,
  );

  @override
  Future<AcquisitionAttempt?> find(String attemptId) => w.store.find(attemptId);

  @override
  Future<List<AcquisitionAttempt>> list({String? pluginId, String? sourceId}) =>
      w.store.list(pluginId: pluginId, sourceId: sourceId);

  @override
  Future<AcquisitionClearCount> clearResolved() => w.store.clearResolved();
}

final class _BrokenStore extends AcquisitionAuditStore {
  @override
  Future<AcquisitionAttempt> start({
    required String pluginId,
    required String pluginName,
    required String sourceId,
    required String title,
    required int creditCost,
    String method = 'credit',
  }) => throw StateError('disk full');

  @override
  Future<AcquisitionAttempt> resolve(
    String attemptId,
    AcquisitionOutcome outcome, {
    String? errorCode,
    String? errorMessage,
    String? libraryBookId,
  }) => throw StateError('disk full');

  @override
  Future<AcquisitionAttempt?> find(String attemptId) async => null;

  @override
  Future<List<AcquisitionAttempt>> list({
    String? pluginId,
    String? sourceId,
  }) async => [];

  @override
  Future<AcquisitionClearCount> clearResolved() =>
      throw StateError('disk full');
}

void main() {
  group('one confirmation, one call', () {
    test('the token of the confirmation goes to the plugin once', () async {
      final w = _World();
      final approval = await w.confirmed();
      expect((await w.row()).outcome, AcquisitionOutcome.pending);
      final end = await w.controller.acquire(approval);
      expect(w.port.calls, hasLength(1));
      expect(w.port.calls.single.token, 'token-1');
      expect(w.port.calls.single.title, _title);
      expect(w.port.calls.single.credits, 1);
      expect(end, isA<AcquisitionEntitled>());
      // The row written at confirm is resolved; no second row.
      final row = await w.row();
      expect(row.id, 'attempt-1');
      expect(row.outcome, AcquisitionOutcome.completed);
      expect(w.events, ['acquire', 'getDownload']);
    });

    test('a second acquire with the same approval sends nothing', () async {
      final w = _World();
      final approval = await w.confirmed();
      await w.controller.acquire(approval);
      final after = w.state;
      expect(await w.controller.acquire(approval), same(after));
      expect(w.port.calls, hasLength(1));
      expect(w.port.refusals, isEmpty);
      expect(await w.rows(), hasLength(1));
    });

    test('concurrent calls make one call', () async {
      final w = _World();
      final gate = Completer<AcquireAnswer>();
      w.answer = (_) => gate.future;
      final approval = await w.confirmed();
      final first = w.controller.acquire(approval);
      // The state left "confirmed" before the first await.
      expect(w.state, isA<AcquisitionAcquiring>());
      final again = await Future.wait([
        w.controller.acquire(approval),
        w.controller.acquire(approval),
      ]);
      expect(again, everyElement(isA<AcquisitionAcquiring>()));
      gate.complete(_owned);
      await first;
      expect(w.port.calls, hasLength(1));
      expect(w.state, isA<AcquisitionEntitled>());
    });

    test('double-tapped confirm and doubled acquire make one call', () async {
      final w = _World();
      await w.controller.load();
      await w.controller.tapPrimaryAction();
      final both = await Future.wait([
        w.controller.confirm(),
        w.controller.confirm(),
      ]);
      final approvals = both.whereType<SpendApproval>().toList();
      expect(approvals, hasLength(1));
      await Future.wait([
        for (final a in [...approvals, ...approvals]) w.controller.acquire(a),
      ]);
      expect(w.port.calls, hasLength(1));
      expect(await w.rows(), hasLength(1));
    });

    test('acquire outside the confirmed state does nothing', () async {
      final w = _World();
      final approval = await w.confirmed();
      // Another controller's state is irrelevant; this one is not confirmed
      // once disposed.
      w.controller.dispose();
      await w.controller.acquire(approval);
      expect(w.port.calls, isEmpty);
      expect((await w.row()).outcome, AcquisitionOutcome.cancelled);
    });

    test('an approval of another controller (another title) is refused, '
        'nothing is sent', () async {
      final w = _World();
      final carmilla = w.build(
        title: const PluginTitle(
          pluginId: 'test.account.credit',
          pluginName: 'Mock Store',
          sourceId: 'c1',
        ),
      );
      await carmilla.load();
      final dracula = await w.confirmed();
      final forCarmilla = await w.confirmed(carmilla);
      // Dracula's approval in Carmilla's confirmed flow: refused and void.
      await carmilla.acquire(dracula);
      expect(w.port.calls, isEmpty);
      expect(dracula.isUsed, isTrue);
      expect(w.state, isA<AcquisitionReady>());
      expect(carmilla.state, isA<AcquisitionConfirmed>());
      // Carmilla's own confirmation still covers exactly Carmilla.
      await carmilla.acquire(forCarmilla);
      expect(w.port.calls.single.title.sourceId, 'c1');
      expect(w.port.calls.single.token, 'token-2');
      // Dracula's approval stays spent.
      expect(await w.controller.acquire(dracula), isA<AcquisitionReady>());
      expect(w.port.calls, hasLength(1));
    });

    test('an expired approval sends nothing and is not uncertain', () async {
      final w = _World();
      final approval = await w.confirmed();
      w.clock.advance(_s * 60);
      final end = await w.controller.acquire(approval);
      expect(w.port.calls, isEmpty);
      expect(end, isA<AcquisitionReady>());
      final row = await w.row();
      expect(row.outcome, AcquisitionOutcome.failed);
      expect(row.errorCode, 'confirmation-expired');
    });

    test('59 seconds after confirm the call still goes out', () async {
      final w = _World();
      final approval = await w.confirmed();
      w.clock.advance(_s * 59);
      await w.controller.acquire(approval);
      expect(w.port.calls, hasLength(1));
    });

    test('load, refresh and retry do nothing while the call runs', () async {
      final w = _World();
      final gate = Completer<AcquireAnswer>();
      w.answer = (_) => gate.future;
      final run = w.controller.acquire(await w.confirmed());
      final detailsCalls = w.details.calls;
      final accountCalls = w.account.calls;
      await w.controller.load();
      await w.controller.refreshAccount();
      await w.controller.retry();
      await w.controller.cancelConfirmation();
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      expect(w.details.calls, detailsCalls);
      expect(w.account.calls, accountCalls);
      expect(w.state, isA<AcquisitionAcquiring>());
      gate.complete(_owned);
      await run;
      expect(w.port.calls, hasLength(1));
    });
  });

  group('ownership claims are verified with getDownload', () {
    test('owned and verified: entitled, completed', () async {
      final w = _World()..balanceAfter = 2;
      expect(await w.spend(), isA<AcquisitionEntitled>());
      expect(w.entitlement.calls, [_title]);
      expect((await w.row()).outcome, AcquisitionOutcome.completed);
    });

    test('owned but getDownload says not entitled: unverified', () async {
      final w = _World()..entitled = const EntitlementDenied();
      final end = await w.spend();
      expect(end, isA<AcquisitionUnverified>());
      expect(end.message, 'The store did not confirm this title');
      expect(end.canRetry, isFalse);
      final row = await w.row();
      expect(row.outcome, AcquisitionOutcome.unverified);
      expect(row.errorCode, 'not-entitled');
      expect(row.libraryBookId, isNull);
    });

    test('owned but getDownload fails: unverified with its code', () async {
      final w = _World()..entitled = const EntitlementUnknown('network');
      expect(await w.spend(), isA<AcquisitionUnverified>());
      expect((await w.row()).errorCode, 'network');
    });

    test('a throwing entitlement port counts as not verified', () async {
      final w = _World();
      w.entitlement.handler = (_) => throw StateError('boom');
      expect(await w.spend(), isA<AcquisitionUnverified>());
    });

    test('already owned: verified, download can start, nothing recorded as '
        'spent', () async {
      final w = _World()
        ..answering = const AcquireRejected(
          'not-entitled',
          reason: 'already-owned',
        );
      expect(await w.spend(), isA<AcquisitionEntitled>());
      expect(w.events, ['acquire', 'getDownload']);
      expect(w.port.calls, hasLength(1));
      final row = await w.row();
      expect(row.outcome, AcquisitionOutcome.failed);
      expect(row.errorCode, 'not-entitled');
      expect(row.errorMessage, 'already-owned');
    });

    test('already owned but not verified: unverified', () async {
      final w = _World()
        ..answering = const AcquireRejected(
          'not-entitled',
          reason: 'already-owned',
        )
        ..entitled = const EntitlementDenied();
      expect(await w.spend(), isA<AcquisitionUnverified>());
      expect((await w.row()).outcome, AcquisitionOutcome.unverified);
    });

    test('after an unverified claim every later sheet warns', () async {
      final w = _World()..entitled = const EntitlementDenied();
      await w.spend();
      await w.controller.load();
      await w.controller.tapPrimaryAction();
      final state = w.state as AcquisitionConfirming;
      expect(state.sheet.warning, ConfirmationStrings.duplicateRisk);
    });

    test('pending: waiting, the row stays pending, acquire is not '
        'repeated', () async {
      final w = _World()..answering = const AcquireAccepted(pending: true);
      final end = await w.spend();
      expect(end, isA<AcquisitionPending>());
      expect(end.message, 'Waiting for Mock Store to confirm');
      expect((await w.row()).outcome, AcquisitionOutcome.pending);
      expect(w.entitlement.calls, isEmpty);
      expect(w.port.calls, hasLength(1));
    });
  });

  group('clean refusals', () {
    test(
      'insufficient credits: message, balance refreshed, no route',
      () async {
        final w = _World()
          ..answering = const AcquireRejected(
            'not-entitled',
            reason: 'insufficient-credits',
          );
        final approval = await w.confirmed();
        final before = w.account.calls;
        final end = await w.controller.acquire(approval);
        expect(end, isA<AcquisitionRefused>());
        expect(end.message, 'Not enough credits');
        expect(end.canRetry, isFalse);
        expect(w.account.calls, before + 1);
        expect(w.entitlement.calls, isEmpty);
        final row = await w.row();
        expect(row.outcome, AcquisitionOutcome.failed);
        expect(row.errorCode, 'not-entitled');
        expect(row.errorMessage, 'insufficient-credits');
        // "Try again" offers nothing.
        await w.controller.retry();
        expect(w.state, same(end));
      },
    );

    test('not-entitled without a reason and a short balance reads as not '
        'enough credits', () async {
      final w = _World()
        ..answering = const AcquireRejected('not-entitled')
        ..balanceAfter = 0;
      expect((await w.spend()).message, 'Not enough credits');
    });

    test('unknown reason: generic sentence and the reason as plain text cut '
        'to 200 characters', () async {
      final reason = '<b>\u202Esk-SECRET ${'r' * 300}';
      final w = _World()
        ..answering = AcquireRejected('not-entitled', reason: reason);
      final end = await w.spend() as AcquisitionRefused;
      expect(end.message, "You can't get this title with this account");
      expect(end.canRetry, isFalse);
      final detail = end.detail!;
      expect(detail, hasLength(200));
      expect(detail, startsWith('<b> sk-SECRET r'));
      expect(detail, isNot(contains('\u202E')));
      final row = await w.row();
      expect(row.errorCode, 'not-entitled');
      expect(row.errorMessage, startsWith('<b> [redacted] r'));
      expect(row.errorMessage, isNot(contains('sk-SECRET')));
    });

    test('unknown reason falls back to the plugin message', () async {
      final w = _World()
        ..answering = const AcquireRejected(
          'not-entitled',
          message: 'Region locked',
        );
      expect((await w.spend() as AcquisitionRefused).detail, 'Region locked');
    });

    test('not found: the title is gone', () async {
      final w = _World()
        ..answering = const AcquireRejected(
          'not-entitled',
          reason: 'not-found',
        );
      expect(await w.spend(), isA<AcquisitionNotFound>());
      expect((await w.row()).outcome, AcquisitionOutcome.failed);
    });

    test('auth required: sign in to continue, recorded failed', () async {
      final w = _World()..answering = const AcquireRejected('auth-required');
      final end = await w.spend();
      expect(end.message, 'Sign in to Mock Store to continue');
      expect((await w.row()).errorCode, 'auth-required');
    });

    test('rate limited: try again asks for a new confirmation, no '
        'warning', () async {
      final w = _World()..answering = const AcquireRejected('rate-limited');
      final end = await w.spend();
      expect(end.canRetry, isTrue);
      await w.controller.retry();
      final sheet = (w.state as AcquisitionConfirming).sheet;
      expect(sheet.warning, isNull);
      expect(w.port.calls, hasLength(1));
    });
  });

  group('a store that asks to wait (SRD-425)', () {
    // The waiting time comes from a store: missing, negative and absurd ones
    // leave the plain text; a good one is carried on the state.
    final waits = <String, (int?, int?)>{
      'missing': (null, null),
      'zero': (0, null),
      'negative': (-5, null),
      'an absurd one': (86400 * 400, null),
      'forty seconds': (40, 40),
      'an hour': (3600, 3600),
    };
    for (final MapEntry(:key, :value) in waits.entries) {
      final (asked, kept) = value;
      test('acquire rate limited with $key', () async {
        final w = _World()
          ..answering = AcquireRejected(
            'rate-limited',
            retryAfterSeconds: asked,
          );
        final end = await w.spend();
        expect(end, isA<AcquisitionRefused>());
        expect(end.message, AcquisitionStrings.rateLimited);
        expect((end as AcquisitionRefused).retryAfterSeconds, kept);
      });
      test('balance read rate limited with $key', () async {
        final w = _World()
          ..answering = AcquireNotSent(
            'unavailable',
            reason: 'balance-unavailable',
            retryAfterSeconds: asked,
          );
        final end = await w.spend();
        expect(end.message, AcquisitionStrings.balanceNotChecked);
        expect((end as AcquisitionRefused).retryAfterSeconds, kept);
      });
    }

    test(
      '"Try again" never reuses an approval, whatever the wait was',
      () async {
        final w = _World()
          ..answering = const AcquireRejected(
            'rate-limited',
            retryAfterSeconds: 10,
          );
        final first = await w.confirmed();
        await w.controller.acquire(first);
        expect(w.port.calls, hasLength(1));
        await w.controller.retry();
        expect(w.state, isA<AcquisitionConfirming>(), reason: 'asks anew');
        // The old approval is spent: presenting it again sends nothing.
        await w.controller.acquire(first);
        expect(w.port.calls, hasLength(1));
        final next = (await w.controller.confirm())!;
        expect(next, isNot(same(first)));
        expect(w.port.calls, hasLength(1), reason: 'nothing sent meanwhile');
      },
    );

    test('a refusal that is not about waiting carries no wait', () async {
      final w = _World()
        ..answering = const AcquireNotSent(
          'confirmation-refused',
          reason: 'expired',
        );
      final end = await w.spend();
      expect((end as AcquisitionRefused).retryAfterSeconds, isNull);
    });
  });

  group('failures before the call was sent', () {
    test('a runtime refusal is failed, never unknown, and retry asks again '
        'without a warning', () async {
      final w = _World()
        ..answering = const AcquireNotSent(
          'confirmation-refused',
          reason: 'expired',
        );
      final end = await w.spend();
      expect(end, isA<AcquisitionRefused>());
      expect(end, isNot(isA<AcquisitionUncertain>()));
      expect(end.canRetry, isTrue);
      final row = await w.row();
      expect(row.outcome, AcquisitionOutcome.failed);
      expect(row.errorCode, 'confirmation-refused');
      await w.controller.retry();
      expect((w.state as AcquisitionConfirming).sheet.warning, isNull);
      final next = (await w.controller.confirm())!;
      await w.controller.acquire(next);
      // The fake gate passed both through; two confirmations, two tokens.
      expect(w.port.calls.map((c) => c.token), ['token-1', 'token-2']);
    });

    test('the balance could not be read before the spend: the screen says that '
        'nothing was spent, and retry asks again without a warning', () async {
      final w = _World()
        ..answering = const AcquireNotSent(
          'unavailable',
          reason: 'balance-unavailable',
        );
      final end = await w.spend();
      expect(end, isA<AcquisitionRefused>());
      expect(
        end.message,
        'Nothing was spent: your credit balance could not be checked. '
        'Try again.',
      );
      expect(end.canRetry, isTrue);
      expect((await w.row()).outcome, AcquisitionOutcome.failed);
      await w.controller.retry();
      expect((w.state as AcquisitionConfirming).sheet.warning, isNull);
    });

    test('suspended or disabled plugin: failed with its code', () async {
      for (final code in ['suspended', 'disabled', 'not-installed']) {
        final w = _World()..answering = AcquireNotSent(code);
        expect(await w.spend(), isA<AcquisitionRefused>());
        final row = await w.row();
        expect(row.outcome, AcquisitionOutcome.failed, reason: code);
        expect(row.errorCode, code);
      }
    });
  });

  group('uncertain outcome after confirmation', () {
    test('timeout on the clock: unknown, balance refreshed, message', () async {
      final w = _World();
      final gate = Completer<AcquireAnswer>();
      w.answer = (_) => gate.future;
      final run = w.controller.acquire(await w.confirmed());
      w.clock.advance(_s * 120);
      final calledAt = w.clock.now();
      gate.complete(_timeout);
      final end = await run;
      expect(end, isA<AcquisitionUncertain>());
      expect(end.message, 'We could not confirm whether this went through');
      expect(end.canRetry, isTrue);
      expect(w.accountCalls.last, calledAt);
      final row = await w.row();
      expect(row.outcome, AcquisitionOutcome.unknown);
      expect(row.errorCode, 'plugin-fault');
      expect(row.errorMessage, 'timeout');
      // No drop: ownership is not assumed and not probed.
      expect(w.entitlement.calls, isEmpty);
    });

    test('network after sending and a throwing port are uncertain', () async {
      final net = _World()
        ..answering = const AcquireNoAnswer('network', reason: 'offline');
      expect(await net.spend(), isA<AcquisitionUncertain>());
      final thrown = _World()
        ..answer = ((_) => throw StateError('isolate died'));
      expect(await thrown.spend(), isA<AcquisitionUncertain>());
      expect((await thrown.row()).errorCode, 'exception');
    });

    test('balance shows the spend and getDownload succeeds: owned, '
        'completed, no second spend', () async {
      final w = _World()
        ..answering = _timeout
        ..balanceAfter = 2;
      expect(await w.spend(), isA<AcquisitionEntitled>());
      expect(w.events, ['acquire', 'getDownload']);
      expect(w.port.calls, hasLength(1));
      expect((await w.row()).outcome, AcquisitionOutcome.completed);
    });

    test('balance dropped but getDownload refuses: still uncertain', () async {
      final w = _World()
        ..answering = _timeout
        ..balanceAfter = 2
        ..entitled = const EntitlementDenied();
      expect(await w.spend(), isA<AcquisitionUncertain>());
      expect((await w.row()).outcome, AcquisitionOutcome.unknown);
    });

    test('balance refresh fails: uncertain, and try again offers no spend '
        'while the balance is unknown', () async {
      final w = _World()..answering = _timeout;
      final approval = await w.confirmed();
      w.accountError = const AcquisitionCallError('network');
      expect(await w.controller.acquire(approval), isA<AcquisitionUncertain>());
      w.clock.advance(_s * 61);
      await w.controller.retry();
      expect(w.state, isA<AcquisitionReady>());
      expect(
        (w.state as AcquisitionReady).decision.action,
        isA<BalanceUnknownAction>(),
      );
      expect(w.port.calls, hasLength(1));
    });

    test('try again shows a new sheet with the duplicate warning and spends '
        'only after a new confirm, with a new token', () async {
      final w = _World()..answering = _timeout;
      await w.spend();
      await w.controller.retry();
      final sheet = (w.state as AcquisitionConfirming).sheet;
      expect(
        sheet.warning,
        'You may already have been charged. Check your account first.',
      );
      expect(sheet.texts, contains(sheet.warning));
      expect(w.port.calls, hasLength(1));
      final next = (await w.controller.confirm())!;
      await w.controller.acquire(next);
      expect(w.port.calls.map((c) => c.token), ['token-1', 'token-2']);
      final rows = await w.rows();
      expect(rows, hasLength(2));
      expect(rows.last.outcome, AcquisitionOutcome.unknown);
    });

    test('the warning stays after cancel and a new tap', () async {
      final w = _World()..answering = _timeout;
      await w.spend();
      await w.controller.retry();
      await w.controller.cancelConfirmation();
      await w.controller.tapPrimaryAction();
      expect(
        (w.state as AcquisitionConfirming).sheet.warning,
        ConfirmationStrings.duplicateRisk,
      );
    });

    test('try again finds the title owned: no sheet, nothing spent', () async {
      final w = _World()
        ..answering = _timeout
        ..ownsAfter = true;
      await w.spend();
      await w.controller.retry();
      expect(w.state, isA<AcquisitionReady>());
      expect(
        (w.state as AcquisitionReady).decision.action,
        isA<DownloadOwnedAction>(),
      );
    });

    test('try again while offline shows no sheet', () async {
      final w = _World()..answering = _timeout;
      await w.spend();
      w.connectivity.isOnline = false;
      await w.controller.retry();
      expect(w.state.message, 'You are offline');
      expect(w.state, isA<AcquisitionReady>());
    });
  });

  group('the record is kept whatever the screen does', () {
    test('leaving during the call still records the outcome', () async {
      final w = _World();
      final gate = Completer<AcquireAnswer>();
      w.answer = (_) => gate.future;
      final run = w.controller.acquire(await w.confirmed());
      w.controller.dispose();
      gate.complete(_timeout);
      await run;
      expect((await w.row()).outcome, AcquisitionOutcome.unknown);
    });

    test('leaving during an owned claim records it unverified', () async {
      final w = _World();
      final gate = Completer<AcquireAnswer>();
      w.answer = (_) => gate.future;
      final run = w.controller.acquire(await w.confirmed());
      w.controller.dispose();
      gate.complete(_owned);
      await run;
      expect(w.entitlement.calls, isEmpty);
      expect((await w.row()).outcome, AcquisitionOutcome.unverified);
    });

    test('a failing audit store does not change the outcome', () async {
      final w = _World();
      final approval = await w.confirmed();
      w.store = _BrokenStore();
      expect(await w.controller.acquire(approval), isA<AcquisitionEntitled>());
    });
  });

  group('mapAcquireAnswer', () {
    test('the table', () {
      AcquireOutcomeKind kind(AcquireAnswer a) => mapAcquireAnswer(a).kind;
      expect(kind(_owned), AcquireOutcomeKind.owned);
      expect(
        kind(const AcquireAccepted(pending: true)),
        AcquireOutcomeKind.pending,
      );
      expect(
        kind(const AcquireRejected('not-entitled', reason: 'already-owned')),
        AcquireOutcomeKind.alreadyOwned,
      );
      expect(
        kind(
          const AcquireRejected('not-entitled', reason: 'insufficient-credits'),
        ),
        AcquireOutcomeKind.insufficientCredits,
      );
      expect(
        kind(const AcquireRejected('not-entitled', reason: 'not-found')),
        AcquireOutcomeKind.notFound,
      );
      expect(
        kind(const AcquireRejected('not-entitled', reason: 'x')),
        AcquireOutcomeKind.notEntitled,
      );
      expect(
        kind(const AcquireRejected('auth-required')),
        AcquireOutcomeKind.signInRequired,
      );
      expect(
        kind(const AcquireRejected('rate-limited')),
        AcquireOutcomeKind.rateLimited,
      );
      // A "rejection" with a code that is not a clean refusal is doubted.
      expect(
        kind(const AcquireRejected('network')),
        AcquireOutcomeKind.uncertain,
      );
      expect(kind(const AcquireNotSent('x')), AcquireOutcomeKind.notSent);
      expect(kind(_timeout), AcquireOutcomeKind.uncertain);
      expect(mapAcquireAnswer(_owned).needsVerification, isTrue);
    });

    test('plain reason text never ends inside a surrogate pair', () {
      final text = '${'a' * 199}\u{1F600}tail';
      expect(plainReasonText(text), 'a' * 199);
      expect(plainReasonText('  \u0007 '), isNull);
      expect(plainReasonText(null), isNull);
    });
  });

  group('a clear keeps the records that guard a second spend (SRD-217)', () {
    Future<void> seed(_World w, AcquisitionOutcome outcome) async {
      final a = await w.store.start(
        pluginId: _title.pluginId,
        pluginName: _title.pluginName,
        sourceId: _title.sourceId,
        title: 'Dracula',
        creditCost: 1,
      );
      if (outcome != AcquisitionOutcome.pending) {
        await w.store.resolve(a.id, outcome, errorCode: 'x');
      }
    }

    test('an unknown record survives a clear and the next sheet still '
        'warns', () async {
      final w = _World();
      await seed(w, AcquisitionOutcome.completed);
      await seed(w, AcquisitionOutcome.unknown);
      final count = await w.store.clearResolved();
      expect((count.deleted, count.kept), (1, 1));

      final again = w.build();
      await again.load();
      expect(await again.tapPrimaryAction(), ActionGate.confirm);
      expect(
        (again.state as AcquisitionConfirming).sheet.warning,
        ConfirmationStrings.duplicateRisk,
      );
      expect(w.port.calls, isEmpty);
    });

    test('a pending record survives a clear and still blocks a second '
        'spend', () async {
      final w = _World();
      await seed(w, AcquisitionOutcome.completed);
      await seed(w, AcquisitionOutcome.pending);
      await w.store.clearResolved();

      final again = w.build();
      await again.load();
      expect(await again.tapPrimaryAction(), isNot(ActionGate.confirm));
      expect(w.port.calls, isEmpty);
      expect((await w.rows()).single.outcome, AcquisitionOutcome.pending);
    });
  });
}
