// The sign-in hand-off of the acquisition controller (task SRD-208;
// book-acquisition spec "Sign-in hand-off", "Uncertain outcome after
// confirmation", "Pending acquisitions").
library;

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
const _other = PluginTitle(
  pluginId: 'test.account.credit',
  pluginName: 'Mock Store',
  sourceId: 'd2',
);
const _header = AcquisitionHeader(title: 'Dracula', authors: ['Bram Stoker']);
const _authRequired = AcquisitionCallError('auth-required');
const _signInText = 'Sign in to Mock Store to continue';
const _s = Duration(seconds: 1);

AcquisitionDetails _credit() =>
    const AcquisitionDetails(title: 'Dracula', methods: ['credit'], credits: 1);

final class _World {
  _World({AcquisitionAuditStore? audit, PendingAcquisitions? pending})
    : clock = FakeClock(DateTime.utc(2026, 3, 5, 12)) {
    store =
        audit ??
        InMemoryAcquisitionAuditStore(
          redact: (_, text) => text,
          newId: () => 'attempt-${++_ids}',
          clock: clock.now,
        );
    details = FakeDetailsPort((_, _) async {
      final e = detailsError;
      if (e != null) throw e;
      return _credit();
    });
    account = FakeAccountPort((_, _) async {
      final e = accountError;
      if (e != null) throw e;
      return AccountSnapshot(account: accountNow, updatedAt: clock.now());
    });
    acquirer = FakeAcquirePort((_) async => acquireAnswer);
    entitlement = FakeEntitlementPort((_) async => entitlementAnswer);
    signIn = FakeSignInPort((_) async {
      final r = signInResult;
      if (r is SignInSucceeded) {
        detailsError = null;
        accountError = null;
        entitlementAnswer = const EntitlementVerified();
        accountNow = const AcquisitionAccount.signedIn(balance: 3);
      }
      return r;
    });
    service =
        pending ??
        PendingAcquisitions(
          entitlement: entitlement,
          connectivity: connectivity,
          clock: clock,
          audit: store,
        );
    controller = build();
  }

  final FakeClock clock;
  final connectivity = FakeConnectivity();
  late final AcquisitionAuditStore store;
  late final FakeDetailsPort details;
  late final FakeAccountPort account;
  late final FakeAcquirePort acquirer;
  late final FakeEntitlementPort entitlement;
  late final FakeSignInPort signIn;
  late final PendingAcquisitions service;
  late final AcquisitionController controller;
  var _ids = 0;
  var _tokens = 0;

  Object? detailsError;
  Object? accountError;
  AcquisitionAccount accountNow = const AcquisitionAccount.signedIn(balance: 3);
  AcquireAnswer acquireAnswer = const AcquireAccepted(pending: false);
  EntitlementAnswer entitlementAnswer = const EntitlementVerified();
  SignInResult signInResult = const SignInSucceeded();

  AcquisitionController build() {
    final c = AcquisitionController(
      generations: FakePluginGenerations(),
      title: _title,
      header: _header,
      details: details,
      account: account,
      library: FakeLibraryLookup(),
      connectivity: connectivity,
      clock: clock,
      audit: store,
      acquirer: acquirer,
      entitlement: entitlement,
      pending: service,
      signIn: signIn,
      newToken: () => 'token-${++_tokens}',
    );
    addTearDown(c.dispose);
    return c;
  }

  AcquisitionReady get ready => controller.state as AcquisitionReady;

  Future<List<AcquisitionAttempt>> rows() => store.list();

  /// Loads, taps "Use 1 credit", confirms.
  Future<SpendApproval> confirm([AcquisitionController? c]) async {
    final ctl = c ?? controller;
    await ctl.load();
    expect(await ctl.tapPrimaryAction(), ActionGate.confirm);
    return (await ctl.confirm())!;
  }

  Future<void> pass(int seconds) async {
    for (var i = 0; i < seconds; i++) {
      clock.advance(_s);
      for (var j = 0; j < 20; j++) {
        await Future<void>.delayed(Duration.zero);
      }
    }
  }
}

void _expectSignedOut(AcquisitionState state, {bool notice = true}) {
  switch (state) {
    case AcquisitionReady():
      expect(state.decision.action, isA<SignInAction>());
      expect(state.decision.action.label, 'Sign in');
      expect(state.account.signedIn, isFalse);
      expect(state.message, notice ? _signInText : isNull);
    case AcquisitionSignInRequired():
      expect(state.message, _signInText);
      expect(state.actionLabel, 'Sign in');
    default:
      fail('Not a signed-out state: ${state.name}');
  }
}

void main() {
  group('auth-required maps to one signed-out state at every entry point', () {
    test('details load', () async {
      final w = _World()..detailsError = _authRequired;
      await w.controller.load();
      _expectSignedOut(w.controller.state);
      expect(w.controller.state, isA<AcquisitionSignInRequired>());
      expect(w.controller.state.canRetry, isFalse);
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
    });

    test('account refresh on load and by refreshAccount', () async {
      final w = _World()..accountError = _authRequired;
      await w.controller.load();
      _expectSignedOut(w.controller.state, notice: false);
      final w2 = _World();
      await w2.controller.load();
      expect(w2.ready.decision.action, isA<UseCreditsAction>());
      w2.accountError = _authRequired;
      await w2.controller.refreshAccount();
      _expectSignedOut(w2.controller.state, notice: false);
    });

    test('cost check: stale details and stale account', () async {
      final w = _World();
      await w.controller.load();
      w.clock.advance(_s * 61);
      w.detailsError = _authRequired;
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
      _expectSignedOut(w.controller.state);
      expect(await w.controller.confirm(), isNull);

      final v = _World();
      await v.controller.load();
      v.clock.advance(_s * 61);
      v.accountError = _authRequired;
      expect(await v.controller.tapPrimaryAction(), ActionGate.unavailable);
      _expectSignedOut(v.controller.state, notice: false);
      expect(await v.rows(), isEmpty);
    });

    test('confirm-time refresh voids the sheet and issues nothing', () async {
      final w = _World();
      await w.controller.load();
      expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
      w.clock.advance(_s * 61);
      w.accountError = _authRequired;
      expect(await w.controller.confirm(), isNull);
      _expectSignedOut(w.controller.state, notice: false);
      expect(w.acquirer.calls, isEmpty);
      for (final row in await w.rows()) {
        expect(row.outcome, AcquisitionOutcome.cancelled);
      }
    });

    for (final (name, answer) in <(String, AcquireAnswer)>[
      ('rejected', const AcquireRejected('auth-required')),
      ('not sent', const AcquireNotSent('auth-required')),
    ]) {
      test(
        'acquire $name: signed out, approval void, nothing completed',
        () async {
          final w = _World()..acquireAnswer = answer;
          final approval = await w.confirm();
          final state = await w.controller.acquire(approval);
          _expectSignedOut(state);
          expect(w.controller.state, same(state));
          final rows = await w.rows();
          expect(rows.single.outcome, AcquisitionOutcome.failed);
          expect(rows.single.errorCode, 'auth-required');
          expect(w.acquirer.calls.length, 1);
          // The approval is spent; nothing re-spends with it.
          final again = w.controller.redeemApproval(
            approval,
            pluginId: _title.pluginId,
            sourceId: _title.sourceId,
            credits: 1,
          );
          expect(again, isA<ApprovalRefused>());
          expect(await w.controller.acquire(approval), same(state));
          expect(w.acquirer.calls.length, 1);
          // No balance refresh could undo the signed-out state.
          expect(w.controller.state, isNot(isA<AcquisitionConfirming>()));
        },
      );
    }

    test('acquire: the refresh after a refusal found auth-required', () async {
      final w = _World()
        ..acquireAnswer = const AcquireRejected(
          'not-entitled',
          reason: 'insufficient-credits',
        );
      final approval = await w.confirm();
      w.accountError = _authRequired;
      _expectSignedOut(await w.controller.acquire(approval));
    });

    test('entitlement verification after owned: signed out, row kept '
        'unverified, next sheet warns', () async {
      final w = _World()
        ..entitlementAnswer = const EntitlementUnknown('auth-required');
      final state = await w.controller.acquire(await w.confirm());
      _expectSignedOut(state);
      expect((await w.rows()).single.outcome, AcquisitionOutcome.unverified);
      w.entitlementAnswer = const EntitlementDenied();
      await w.controller.startSignIn();
      expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
      expect(
        (w.controller.state as AcquisitionConfirming).sheet.warning,
        ConfirmationStrings.duplicateRisk,
      );
    });

    test('uncertain acquire whose check hits auth-required', () async {
      final w = _World()
        ..acquireAnswer = const AcquireNoAnswer(
          'plugin-fault',
          reason: 'timeout',
        );
      final approval = await w.confirm();
      w.accountError = _authRequired;
      _expectSignedOut(await w.controller.acquire(approval));
      expect((await w.rows()).single.outcome, AcquisitionOutcome.unknown);
    });

    test(
      'pending polling: signed out, watch keeps going, nothing spent',
      () async {
        final w = _World()
          ..acquireAnswer = const AcquireAccepted(pending: true)
          ..entitlementAnswer = const EntitlementUnknown('auth-required');
        await w.controller.acquire(await w.confirm());
        await w.pass(2);
        final state = w.controller.state as AcquisitionSignInRequired;
        expect(state.pendingBehind, isTrue);
        _expectSignedOut(state);
        await w.pass(130);
        expect(w.service.find(_title)!.phase, PendingPhase.stillWaiting);
        expect(w.acquirer.calls, hasLength(1));
        // Signing in shows the pending state again, never a spend.
        w.signInResult = const SignInSucceeded();
        await w.controller.startSignIn();
        expect(w.controller.state, isA<AcquisitionStillWaiting>());
        expect(w.acquirer.calls, hasLength(1));
        expect((await w.rows()).single.outcome, AcquisitionOutcome.pending);
      },
    );
  });

  group('sign-in', () {
    test('success reloads details and account and lands in ready', () async {
      final w = _World()..accountError = _authRequired;
      await w.controller.load();
      _expectSignedOut(w.controller.state, notice: false);
      final detailsBefore = w.details.calls;
      final accountBefore = w.account.calls;
      await w.controller.startSignIn();
      expect(w.signIn.calls, 1);
      expect(w.details.calls, detailsBefore + 1);
      expect(w.account.calls, accountBefore + 1);
      expect(w.ready.decision.action, isA<UseCreditsAction>());
      expect(w.ready.balanceLabel, '3 credits');
      expect(w.controller.title, _title);
    });

    test('details load failure: success returns to the same title', () async {
      final w = _World()..detailsError = _authRequired;
      await w.controller.load();
      await w.controller.startSignIn();
      expect(w.ready.details.title, 'Dracula');
      expect(w.ready.decision.action, isA<UseCreditsAction>());
    });

    test(
      'no automatic respend: a new tap and a new confirm are needed',
      () async {
        final w = _World()
          ..acquireAnswer = const AcquireRejected('auth-required');
        final old = await w.confirm();
        await w.controller.acquire(old);
        expect(w.acquirer.calls, hasLength(1));
        await w.controller.startSignIn();
        expect(w.ready.decision.action, isA<UseCreditsAction>());
        expect(w.acquirer.calls, hasLength(1), reason: 'nothing resent');
        expect(w.controller.state, isA<AcquisitionReady>());
        // The old approval stays dead.
        expect(
          w.controller.redeemApproval(
            old,
            pluginId: _title.pluginId,
            sourceId: _title.sourceId,
            credits: 1,
          ),
          isA<ApprovalRefused>(),
        );
        expect(await w.controller.acquire(old), isA<AcquisitionReady>());
        expect(w.acquirer.calls, hasLength(1));
        // Only a fresh tap and confirm reaches the plugin, with a fresh token.
        w.acquireAnswer = const AcquireAccepted(pending: false);
        expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
        expect(w.acquirer.calls, hasLength(1));
        await w.controller.acquire((await w.controller.confirm())!);
        expect(w.acquirer.calls, hasLength(2));
        expect(w.acquirer.calls.map((c) => c.token).toSet(), hasLength(2));
      },
    );

    test(
      'sign-in is refused while a confirmation is open or running',
      () async {
        final w = _World();
        await w.controller.load();
        await w.controller.startSignIn();
        expect(w.signIn.calls, 0, reason: 'signed in: nothing to do');
        expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
        await w.controller.startSignIn();
        final approval = await w.controller.confirm();
        await w.controller.startSignIn();
        expect(w.signIn.calls, 0);
        expect(w.controller.state, isA<AcquisitionConfirmed>());
        expect(approval, isNotNull);
      },
    );

    test(
      'cancelled: same signed-out state, no notice, nothing recorded',
      () async {
        final w = _World()..accountError = _authRequired;
        await w.controller.load();
        w.signInResult = const SignInCancelled();
        final seen = <AcquisitionState>[];
        final sub = w.controller.changes.listen(seen.add);
        await w.controller.startSignIn();
        await sub.cancel();
        _expectSignedOut(w.controller.state, notice: false);
        expect(seen.whereType<AcquisitionFailed>(), isEmpty);
        expect(await w.rows(), isEmpty);
        expect(w.acquirer.calls, isEmpty);
        // No error loop: the next tap works.
        await w.controller.startSignIn();
        expect(w.signIn.calls, 2);
      },
    );

    test(
      'failed or thrown: signed out with a plain notice, no spend',
      () async {
        final w = _World()..detailsError = _authRequired;
        await w.controller.load();
        w.signInResult = const SignInFailed();
        await w.controller.startSignIn();
        expect(w.controller.state, isA<AcquisitionSignInRequired>());
        expect(w.controller.state.message, AcquisitionStrings.signInFailed);
        w.signIn.handler = (_) async => throw StateError('boom');
        await w.controller.startSignIn();
        expect(w.controller.state.message, AcquisitionStrings.signInFailed);
        expect(w.controller.state.actionLabel, 'Sign in');
        expect(await w.rows(), isEmpty);
      },
    );

    test(
      'a second tap while signing in does nothing; offline makes no call',
      () async {
        final w = _World()..detailsError = _authRequired;
        await w.controller.load();
        final gate = Completer<SignInResult>();
        w.signIn.handler = (_) => gate.future;
        final first = w.controller.startSignIn();
        await w.controller.startSignIn();
        expect(w.signIn.calls, 1);
        expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
        gate.complete(const SignInCancelled());
        await first;
        w.connectivity.isOnline = false;
        await w.controller.startSignIn();
        expect(w.signIn.calls, 1);
        expect(w.controller.state.message, AcquisitionStrings.offlineAtAction);
      },
    );

    test('a sign-in that ends after dispose changes nothing', () async {
      final w = _World()..detailsError = _authRequired;
      await w.controller.load();
      final gate = Completer<SignInResult>();
      w.signIn.handler = (_) => gate.future;
      final run = w.controller.startSignIn();
      w.controller.dispose();
      w.detailsError = null;
      gate.complete(const SignInSucceeded());
      await run;
      expect(w.details.calls, 1);
    });
  });

  group('an unresolved earlier attempt survives a restart', () {
    Future<AcquisitionAttempt> row(
      _World w,
      AcquisitionOutcome? outcome, {
      PluginTitle title = _title,
    }) async {
      final a = await w.store.start(
        pluginId: title.pluginId,
        pluginName: title.pluginName,
        sourceId: title.sourceId,
        title: 'Dracula',
        creditCost: 1,
      );
      if (outcome != null && outcome != AcquisitionOutcome.pending) {
        await w.store.resolve(a.id, outcome, errorCode: 'x');
      }
      return a;
    }

    Future<_World> restarted(AcquisitionOutcome outcome) async {
      final first = _World();
      await row(first, outcome);
      // A new process: new controller, new pending service, same store.
      return _World(audit: first.store);
    }

    test(
      'pending row: still waiting, never a spend, no shared service',
      () async {
        final w = await restarted(AcquisitionOutcome.pending);
        await w.controller.load();
        expect(w.controller.state, isA<AcquisitionPending>());
        expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
        expect(w.service.find(_title), isNotNull);
        expect(await w.controller.confirm(), isNull);
        // Checking runs and, once verified, completes the row.
        await w.pass(2);
        expect(w.controller.state, isA<AcquisitionEntitled>());
        expect((await w.rows()).single.outcome, AcquisitionOutcome.completed);
        expect(w.acquirer.calls, isEmpty);
      },
    );

    test(
      'pending row re-attaches to an existing watch of the service',
      () async {
        final first = _World();
        final a = await row(first, AcquisitionOutcome.pending);
        final shared = PendingAcquisitions(
          entitlement: first.entitlement,
          connectivity: first.connectivity,
          clock: first.clock,
          audit: first.store,
        );
        final watch = shared.watch(
          _title,
          attemptId: a.id,
          bookTitle: 'Dracula',
        );
        addTearDown(shared.dispose);
        final w = _World(audit: first.store, pending: shared);
        await w.controller.load();
        expect(shared.find(_title), same(watch));
        expect(w.controller.state, isA<AcquisitionPending>());
      },
    );

    test('pending row of another title changes nothing', () async {
      final first = _World();
      await row(first, AcquisitionOutcome.pending, title: _other);
      final w = _World(audit: first.store);
      await w.controller.load();
      expect(w.ready.decision.action, isA<UseCreditsAction>());
      expect(w.service.find(_title), isNull);
    });

    for (final outcome in [
      AcquisitionOutcome.unknown,
      AcquisitionOutcome.unverified,
    ]) {
      test(
        '${outcome.name} row: spend only with the duplicate warning',
        () async {
          final w = await restarted(outcome);
          await w.controller.load();
          expect(w.ready.decision.action, isA<UseCreditsAction>());
          expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
          final sheet = (w.controller.state as AcquisitionConfirming).sheet;
          expect(sheet.warning, ConfirmationStrings.duplicateRisk);
          expect(sheet.texts, contains(ConfirmationStrings.duplicateRisk));
        },
      );
    }

    for (final outcome in [
      AcquisitionOutcome.completed,
      AcquisitionOutcome.failed,
      AcquisitionOutcome.cancelled,
    ]) {
      test('${outcome.name} row changes nothing', () async {
        final w = await restarted(outcome);
        await w.controller.load();
        expect(w.ready.decision.action, isA<UseCreditsAction>());
        expect(await w.controller.tapPrimaryAction(), ActionGate.confirm);
        expect(
          (w.controller.state as AcquisitionConfirming).sheet.warning,
          isNull,
        );
        expect(w.service.find(_title), isNull);
      });
    }

    test('an unknown row older than a completed one is settled', () async {
      final first = _World();
      await row(first, AcquisitionOutcome.unknown);
      await row(first, AcquisitionOutcome.completed);
      final w = _World(audit: first.store);
      await w.controller.load();
      await w.controller.tapPrimaryAction();
      expect(
        (w.controller.state as AcquisitionConfirming).sheet.warning,
        isNull,
      );
    });

    test('an unknown row older than a cancelled one still warns', () async {
      final first = _World();
      await row(first, AcquisitionOutcome.unknown);
      await row(first, AcquisitionOutcome.cancelled);
      final w = _World(audit: first.store);
      await w.controller.load();
      await w.controller.tapPrimaryAction();
      expect(
        (w.controller.state as AcquisitionConfirming).sheet.warning,
        ConfirmationStrings.duplicateRisk,
      );
    });

    test('an unreadable history never offers a spend', () async {
      final w = _World(audit: _BrokenStore());
      await w.controller.load();
      expect(w.controller.state, isA<AcquisitionFailed>());
      expect(w.controller.state.canRetry, isTrue);
      expect(await w.controller.tapPrimaryAction(), ActionGate.unavailable);
    });

    test(
      'sign-in on a title with a pending row never offers a spend',
      () async {
        final w = await restarted(AcquisitionOutcome.pending);
        w.entitlementAnswer = const EntitlementUnknown('auth-required');
        await w.controller.load();
        await w.pass(2);
        expect(w.controller.state, isA<AcquisitionSignInRequired>());
        await w.controller.startSignIn();
        expect(w.controller.state, isNot(isA<AcquisitionReady>()));
        expect(w.acquirer.calls, isEmpty);
      },
    );
  });
}

final class _BrokenStore extends AcquisitionAuditStore {
  @override
  Future<List<AcquisitionAttempt>> list({String? pluginId, String? sourceId}) =>
      throw StateError('database is locked');

  @override
  Future<AcquisitionClearCount> clearResolved() =>
      throw StateError('database is locked');

  @override
  Future<AcquisitionAttempt?> find(String attemptId) async => null;

  @override
  Future<AcquisitionAttempt> resolve(
    String attemptId,
    AcquisitionOutcome outcome, {
    String? errorCode,
    String? errorMessage,
    String? libraryBookId,
  }) => throw StateError('database is locked');

  @override
  Future<AcquisitionAttempt> start({
    required String pluginId,
    required String pluginName,
    required String sourceId,
    required String title,
    required int creditCost,
    String method = 'credit',
  }) => throw StateError('database is locked');
}
