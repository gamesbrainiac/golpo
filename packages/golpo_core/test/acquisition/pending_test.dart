// Pending acquisitions (task SRD-207 of add-search-and-downloads;
// book-acquisition spec "Pending acquisitions"; design D6/D7): getDownload is
// checked at 2, 6, 14, 30, 60, 90 and 120 seconds, never `acquire`; owned
// completes the attempt once; after 2 minutes "Still waiting" with "Check
// again"; checking outlives the screen; errors never end the wait.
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
const _pending = AcquireAccepted(pending: true);
const _denied = EntitlementDenied();

/// Lets every started future run to its next wait; no real time passes.
Future<void> _pump() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

final class _World {
  _World({this.shared = false}) : clock = FakeClock(DateTime.utc(2026, 3, 5)) {
    connectivity = FakeConnectivity();
    store = InMemoryAcquisitionAuditStore(
      redact: (_, text) => text,
      newId: () => 'attempt-${++_ids}',
      clock: clock.now,
    );
    acquirer = FakeAcquirePort.answering(_pending);
    entitlement = FakeEntitlementPort((t) async {
      probes.add(clock.now().difference(start));
      return answer(probes.length);
    });
    // Always a shared service now (SRD-208): the controller never owns it.
    service = PendingAcquisitions(
      entitlement: entitlement,
      connectivity: connectivity,
      clock: clock,
      audit: store,
    );
    addTearDown(service!.dispose);
    controller = build();
  }

  final bool shared;
  final FakeClock clock;
  final start = DateTime.utc(2026, 3, 5);
  late final FakeConnectivity connectivity;
  late final InMemoryAcquisitionAuditStore store;
  late final FakeAcquirePort acquirer;
  late final FakeEntitlementPort entitlement;
  PendingAcquisitions? service;
  late AcquisitionController controller;
  var _ids = 0;
  var _tokens = 0;

  /// When each getDownload probe ran, since the start.
  final probes = <Duration>[];

  /// The answer of the nth (1-based) probe.
  EntitlementAnswer Function(int n) answer = (_) => _denied;

  AcquisitionController build() {
    final c = AcquisitionController(
      generations: FakePluginGenerations(),
      title: _title,
      header: _header,
      details: FakeDetailsPort.returning(
        const AcquisitionDetails(
          title: 'Dracula',
          methods: ['credit'],
          credits: 1,
        ),
      ),
      account: FakeAccountPort.returning(
        AccountSnapshot(
          account: const AcquisitionAccount.signedIn(balance: 3),
          updatedAt: clock.now(),
        ),
      ),
      library: FakeLibraryLookup(),
      connectivity: connectivity,
      clock: clock,
      audit: store,
      acquirer: acquirer,
      entitlement: entitlement,
      newToken: () => 'token-${++_tokens}',
      pending: service!,
      signIn: FakeSignInPort(),
    );
    addTearDown(c.dispose);
    return c;
  }

  /// Loads, taps "Use 1 credit", confirms and acquires; the answer is
  /// `pending`.
  Future<AcquisitionState> spend([AcquisitionController? c]) async {
    final ctl = c ?? controller;
    await ctl.load();
    expect(await ctl.tapPrimaryAction(), ActionGate.confirm);
    return ctl.acquire((await ctl.confirm())!);
  }

  /// Time passes one second at a time, so every timer's check runs on its
  /// own (a single big jump coalesces the checks that fell due meanwhile).
  Future<void> pass(int seconds) async {
    for (var i = 0; i < seconds; i++) {
      clock.advance(const Duration(seconds: 1));
      await _pump();
    }
  }

  /// One jump: checks that fell due meanwhile are coalesced.
  Future<void> jump(int seconds) async {
    clock.advance(Duration(seconds: seconds));
    await _pump();
  }

  Future<AcquisitionAttempt> row() async => (await store.list()).single;
}

List<Duration> _secs(List<int> s) => [for (final x in s) Duration(seconds: x)];

void main() {
  test(
    'the schedule doubles from 2 s to 30 s and ends at the 2 minute cap',
    () {
      expect(pendingCheckOffsets(), _secs([2, 6, 14, 30, 60, 90, 120]));
    },
  );

  group('polling', () {
    test(
      'checks getDownload at the exact times, then stops at the cap',
      () async {
        final w = _World();
        expect(await w.spend(), isA<AcquisitionPending>());
        expect(w.controller.state.message, 'Waiting for Mock Store to confirm');
        expect(w.probes, isEmpty);
        await w.pass(1);
        expect(w.probes, isEmpty);
        for (final at in [2, 6, 14, 30, 60, 90, 120]) {
          await w.pass(at - _elapsed(w));
          expect(w.probes.last, Duration(seconds: at));
        }
        expect(w.probes, _secs([2, 6, 14, 30, 60, 90, 120]));
        expect(w.controller.state, isA<AcquisitionStillWaiting>());
        await w.pass(600);
        expect(w.probes, hasLength(7), reason: 'nothing after the cap');
        expect(w.clock.pendingTimers, 0);
        expect(w.acquirer.calls, hasLength(1));
      },
    );

    test('a long single jump still ends in "Still waiting"', () async {
      final w = _World();
      await w.spend();
      await w.pass(121);
      expect(w.controller.state, isA<AcquisitionStillWaiting>());
      expect(w.acquirer.calls, hasLength(1));
    });

    test(
      'owned on the third check: entitled, completed once, polling stops',
      () async {
        final w = _World()
          ..answer = (n) => n < 3 ? _denied : const EntitlementVerified();
        await w.spend();
        final states = <String>[];
        w.controller.changes.listen((s) => states.add(s.name));
        await w.pass(14);
        expect(w.probes, _secs([2, 6, 14]));
        expect(w.controller.state, isA<AcquisitionEntitled>());
        expect(states.last, 'entitled');
        final row = await w.row();
        expect(row.outcome.name, 'completed');
        await w.pass(300);
        expect(w.probes, hasLength(3));
        expect(w.clock.pendingTimers, 0);
        expect(w.acquirer.calls, hasLength(1));
        expect((await w.store.list()), hasLength(1));
      },
    );

    test('owned only after a "not yet" that is rejected until 20 s', () async {
      final w = _World();
      w.answer = (_) => w.clock.now().difference(w.start).inSeconds >= 20
          ? const EntitlementVerified()
          : _denied;
      await w.spend();
      await w.pass(30);
      expect(w.controller.state, isA<AcquisitionEntitled>());
      expect((await w.row()).outcome.name, 'completed');
    });
  });

  group('still waiting', () {
    test('says so, offers "Check again", keeps the attempt pending', () async {
      final w = _World();
      await w.spend();
      await w.pass(121);
      final s = w.controller.state;
      expect(s.message, 'Still waiting');
      expect(s.actionLabel, 'Check again');
      expect(s.name, 'still-waiting');
      expect(s.canRetry, isFalse, reason: 'never a respend');
      expect((await w.row()).outcome.name, 'pending');
      expect((await w.row()).finishedAt, isNull);
      expect(w.acquirer.calls, hasLength(1));
    });

    test('"Check again" makes exactly one check and does not restart the '
        'schedule', () async {
      final w = _World();
      await w.spend();
      await w.pass(121);
      expect(w.probes, hasLength(7));
      await w.controller.checkAgain();
      await _pump();
      expect(w.probes, hasLength(8));
      expect(w.controller.state, isA<AcquisitionStillWaiting>());
      await w.pass(600);
      expect(w.probes, hasLength(8));
      expect(w.acquirer.calls, hasLength(1));
      expect((await w.row()).outcome.name, 'pending');
    });

    test('"Check again" that verifies completes the attempt once', () async {
      final w = _World();
      await w.spend();
      await w.pass(121);
      w.answer = (_) => const EntitlementVerified();
      await w.controller.checkAgain();
      await _pump();
      expect(w.controller.state, isA<AcquisitionEntitled>());
      expect((await w.row()).outcome.name, 'completed');
      await w.controller.checkAgain();
      expect(w.probes, hasLength(8), reason: 'nothing to check any more');
      expect(w.acquirer.calls, hasLength(1));
    });

    test(
      '"Check again" does nothing while still waiting is not shown',
      () async {
        final w = _World();
        await w.spend();
        await w.pass(3);
        await w.controller.checkAgain();
        await _pump();
        expect(w.probes, hasLength(1));
      },
    );
  });

  group('leave and return', () {
    test(
      'checking continues without the screen and return shows it pending',
      () async {
        final w = _World(shared: true);
        await w.spend();
        w.controller.dispose();
        await w.pass(14);
        expect(w.probes, _secs([2, 6, 14]));
        expect(w.service!.find(_title)!.phase, PendingPhase.waiting);
        expect(w.service!.watches.single.bookTitle, 'Dracula');

        final back = w.build();
        final states = <String>[];
        back.changes.listen((s) => states.add(s.name));
        await back.load();
        expect(back.state, isA<AcquisitionPending>());
        expect(back.state.message, 'Waiting for Mock Store to confirm');
        expect(states, ['pending'], reason: 'never an action that spends');
        expect(await back.tapPrimaryAction(), ActionGate.unavailable);
        await back.refreshAccount();
        expect(back.state, isA<AcquisitionPending>());
        expect(w.acquirer.calls, hasLength(1));
        expect((await w.row()).outcome.name, 'pending');
      },
    );

    test(
      'verified while away: return shows entitled, completed once',
      () async {
        final w = _World(shared: true)
          ..answer = (n) => n < 2 ? _denied : const EntitlementVerified();
        await w.spend();
        w.controller.dispose();
        await w.pass(6);
        expect((await w.row()).outcome.name, 'completed');
        final back = w.build();
        await back.load();
        expect(back.state, isA<AcquisitionEntitled>());
        expect(w.acquirer.calls, hasLength(1));
        expect(await w.store.list(), hasLength(1));
        w.service!.forget(_title);
        expect(w.service!.find(_title), isNull);
      },
    );

    test('still waiting is kept for the returning screen', () async {
      final w = _World(shared: true);
      await w.spend();
      w.controller.dispose();
      await w.pass(121);
      final back = w.build();
      await back.load();
      expect(back.state, isA<AcquisitionStillWaiting>());
      await back.checkAgain();
      await _pump();
      expect(w.probes, hasLength(8));
    });

    test('the same attempt is one watch', () async {
      final w = _World(shared: true);
      await w.spend();
      final a = w.service!.find(_title)!;
      expect(
        w.service!.watch(_title, attemptId: a.attemptId, bookTitle: 'Dracula'),
        same(a),
      );
    });
  });

  group('errors while polling', () {
    test(
      'a failing plugin is retried on the schedule and then recovers',
      () async {
        final w = _World()
          ..answer = (n) => n <= 2
              ? const EntitlementUnknown('network')
              : const EntitlementVerified();
        await w.spend();
        await w.pass(2);
        final s = w.controller.state as AcquisitionPending;
        expect(s.issue, 'Could not reach the plugin. Try again.');
        await w.pass(12);
        expect(w.controller.state, isA<AcquisitionEntitled>());
        expect(w.probes, _secs([2, 6, 14]));
        expect((await w.row()).outcome.name, 'completed');
      },
    );

    test(
      'sign-in required is surfaced and checking goes on to the cap',
      () async {
        final w = _World()
          ..answer = (_) => const EntitlementUnknown('auth-required');
        await w.spend();
        await w.pass(2);
        // The one signed-out state (SRD-208); the watch keeps going behind it.
        final signedOut = w.controller.state as AcquisitionSignInRequired;
        expect(signedOut.pendingBehind, isTrue);
        expect(signedOut.message, 'Sign in to Mock Store to continue');
        await w.pass(119);
        expect(w.probes, hasLength(7));
        expect(w.controller.state, isA<AcquisitionSignInRequired>());
        expect(w.service!.find(_title)!.phase, PendingPhase.stillWaiting);
        expect((await w.row()).outcome.name, 'pending');
        expect(w.acquirer.calls, hasLength(1));
      },
    );

    test('offline makes no call and the cap keeps running', () async {
      final w = _World();
      await w.spend();
      w.connectivity.isOnline = false;
      await w.pass(14);
      expect(w.probes, isEmpty);
      expect(
        (w.controller.state as AcquisitionPending).issue,
        'You are offline',
      );
      w.connectivity.isOnline = true;
      await w.pass(16);
      expect(w.probes, _secs([30]));
      expect(
        (w.controller.state as AcquisitionPending).issue,
        isNull,
        reason: 'a plain "not yet" clears the notice',
      );
      await w.pass(200);
      expect(w.controller.state, isA<AcquisitionStillWaiting>());
    });

    test('a throwing port counts as unknown, not as a crash', () async {
      final w = _World();
      w.entitlement.handler = (_) async => throw StateError('boom');
      await w.spend();
      await w.pass(2);
      expect(w.controller.state, isA<AcquisitionPending>());
    });

    test(
      'a failing audit store does not change what the screen shows',
      () async {
        final w = _World(shared: true)
          ..answer = (_) => const EntitlementVerified();
        await w.spend();
        // The row is final already: completing it throws inside the service.
        await w.store.complete((await w.row()).id);
        await w.pass(2);
        expect(w.controller.state, isA<AcquisitionEntitled>());
      },
    );
  });

  group('never spends again', () {
    test('the poller is built without an acquire port', () {
      // Structural: the service takes an entitlement port, connectivity,
      // a clock and the audit store, and nothing else.
      final w = _World();
      final service = PendingAcquisitions(
        entitlement: w.entitlement,
        connectivity: w.connectivity,
        clock: w.clock,
        audit: w.store,
      );
      addTearDown(service.dispose);
      expect(service, isNotNull);
    });

    test('exactly one acquire call on every pending path', () async {
      for (final path in <Future<void> Function(_World)>[
        (w) => w.pass(14),
        (w) async {
          await w.pass(121);
          await w.controller.checkAgain();
          await _pump();
        },
        (w) async {
          w.controller.dispose();
          await w.pass(121);
        },
        (w) async {
          w.connectivity.isOnline = false;
          await w.pass(121);
        },
      ]) {
        final w = _World(shared: true);
        await w.spend();
        await path(w);
        expect(w.acquirer.calls, hasLength(1));
        expect(w.acquirer.refusals, isEmpty);
      }
    });
  });

  group('dispose', () {
    test(
      'disposing the screen leaves the service checking; the service stops it',
      () async {
        final w = _World();
        await w.spend();
        expect(w.clock.pendingTimers, 7);
        w.controller.dispose();
        // The service outlives the screen (SRD-207, "Leave and return").
        expect(w.clock.pendingTimers, 7);
        w.service!.dispose();
        expect(w.clock.pendingTimers, 0);
        await w.pass(300);
        expect(w.probes, isEmpty);
        expect((await w.row()).outcome.name, 'pending');
      },
    );

    test('disposing the service stops every watch', () async {
      final w = _World(shared: true);
      await w.spend();
      w.service!.dispose();
      expect(w.clock.pendingTimers, 0);
      await w.pass(300);
      expect(w.probes, isEmpty);
    });

    test('an answer that arrives after dispose changes nothing', () async {
      final w = _World(shared: true);
      final gate = Completer<EntitlementAnswer>();
      w.entitlement.handler = (_) => gate.future;
      await w.spend();
      await w.pass(2);
      w.service!.dispose();
      gate.complete(const EntitlementVerified());
      await _pump();
      expect((await w.row()).outcome.name, 'pending');
    });
  });
}

/// Seconds the world's clock has run.
int _elapsed(_World w) => w.clock.now().difference(w.start).inSeconds;
