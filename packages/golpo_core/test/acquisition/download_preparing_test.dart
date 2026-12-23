// "Preparing download" in the download step (add-librivox-debrid task 2.2;
// downloads spec "Waiting while a source prepares a download"). Every wait
// runs on a FakeClock: no real timers.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';

const _title = PluginTitle(
  pluginId: 'org.golpo.librivox',
  pluginName: 'LibriVox',
  sourceId: 'beacon-second-reader',
);

const _limited30 = StartDescriptorFailed('rate-limited', retryAfterSeconds: 30);

void main() {
  late FakeClock clock;
  late FakeDownloadSink sink;
  late List<StartDescriptorResult> script;
  late FakeDownloadDescriptorPort descriptors;
  late AcquisitionEnqueuer enqueuer;
  late List<DateTime> callTimes;

  final descriptor = DownloadManagerRig.descriptor(sizes: [1000]);

  AcquisitionEnqueuer make() => AcquisitionEnqueuer(
    descriptors: descriptors,
    manager: sink,
    clock: clock,
  );

  setUp(() {
    clock = FakeClock();
    sink = FakeDownloadSink();
    script = [];
    callTimes = [];
    // Answers [script] in order; the last answer repeats.
    descriptors = FakeDownloadDescriptorPort((_) async {
      callTimes.add(clock.now());
      return script.length > 1 ? script.removeAt(0) : script.single;
    });
    enqueuer = make();
  });
  tearDown(() => enqueuer.dispose());

  Future<DownloadStartOutcome> start() =>
      enqueuer.start(_title, bookTitle: 'Beacon Second Reader');

  Duration sinceStart(DateTime t) => t.difference(DateTime.utc(2026));

  test('two waits: preparing for about a minute, then queued', () async {
    script = [_limited30, _limited30, StartDescriptorFetched(descriptor)];
    final seen = <DownloadStartOutcome?>[];
    enqueuer.changes.listen((t) => seen.add(enqueuer.statusOf(t)));
    DownloadStartOutcome? out;
    unawaited(start().then((o) => out = o));
    await pumpEventQueue();

    final preparing = enqueuer.statusOf(_title);
    expect(preparing, isA<DownloadPreparing>());
    preparing as DownloadPreparing;
    expect(preparing.since, DateTime.utc(2026));
    expect(preparing.nextCallAt, DateTime.utc(2026).add(seconds(30)));
    expect(sink.requests, isEmpty, reason: 'nothing queued before');

    clock.advance(seconds(29));
    await pumpEventQueue();
    expect(descriptors.calls, 1);
    clock.advance(seconds(1));
    await pumpEventQueue();
    expect(descriptors.calls, 2);
    expect(enqueuer.statusOf(_title), isA<DownloadPreparing>());
    expect(sink.requests, isEmpty);

    clock.advance(seconds(30));
    await pumpEventQueue();
    expect(out, isA<DownloadStarted>());
    expect(descriptors.calls, 3);
    expect(callTimes.map(sinceStart), [
      Duration.zero,
      seconds(30),
      seconds(60),
    ]);
    expect(sink.requests, hasLength(1));
    expect(enqueuer.statusOf(_title), same(out));
    expect(seen.whereType<DownloadPreparing>(), hasLength(2));
    expect(seen.last, isA<DownloadStarted>());
    expect(clock.pendingTimers, 0);
  });

  test('the retry time is clamped to 10 to 120 seconds', () async {
    script = [
      const StartDescriptorFailed('rate-limited', retryAfterSeconds: 1),
      const StartDescriptorFailed('rate-limited', retryAfterSeconds: 3600),
      StartDescriptorFetched(descriptor),
    ];
    unawaited(start());
    await pumpEventQueue();
    clock.advance(seconds(9));
    await pumpEventQueue();
    expect(descriptors.calls, 1);
    clock.advance(seconds(1));
    await pumpEventQueue();
    expect(descriptors.calls, 2);
    clock.advance(seconds(119));
    await pumpEventQueue();
    expect(descriptors.calls, 2);
    clock.advance(seconds(1));
    await pumpEventQueue();
    expect(callTimes.map(sinceStart), [
      Duration.zero,
      seconds(10),
      seconds(130),
    ]);
    expect(enqueuer.statusOf(_title), isA<DownloadStarted>());
  });

  test('the wait helper clamps and ignores other failures', () {
    expect(downloadPrepareWait(_limited30), seconds(30));
    expect(
      downloadPrepareWait(
        const StartDescriptorFailed('rate-limited', retryAfterSeconds: 0),
      ),
      seconds(10),
    );
    expect(
      downloadPrepareWait(const StartDescriptorFailed('rate-limited')),
      isNull,
    );
    expect(
      downloadPrepareWait(
        const StartDescriptorFailed('network', retryAfterSeconds: 30),
      ),
      isNull,
    );
    expect(downloadPrepareWait(StartDescriptorFetched(descriptor)), isNull);
  });

  group('cancel', () {
    test('during a wait: no further call, status forgotten', () async {
      script = [_limited30];
      DownloadStartOutcome? out;
      unawaited(start().then((o) => out = o));
      await pumpEventQueue();
      expect(enqueuer.cancelPreparing(_title), isTrue);
      await pumpEventQueue();
      expect(out, isA<DownloadPrepareCancelled>());
      expect(enqueuer.statusOf(_title), isNull);
      clock.advance(const Duration(hours: 1));
      await pumpEventQueue();
      expect(descriptors.calls, 1);
      expect(sink.requests, isEmpty);
      expect(clock.pendingTimers, 0);
      expect(enqueuer.cancelPreparing(_title), isFalse);
    });

    test('during a call in flight: the token is cancelled and a descriptor '
        'that arrives afterwards is not queued', () async {
      final inFlight = Completer<StartDescriptorResult>();
      CancelToken? token;
      var calls = 0;
      enqueuer = AcquisitionEnqueuer(
        descriptors: _TokenPort((cancel) {
          calls++;
          if (calls == 1) return Future.value(_limited30);
          token = cancel;
          return inFlight.future;
        }),
        manager: sink,
        clock: clock,
      );
      DownloadStartOutcome? out;
      unawaited(start().then((o) => out = o));
      await pumpEventQueue();
      clock.advance(seconds(30));
      await pumpEventQueue();
      expect(calls, 2);
      expect(enqueuer.cancelPreparing(_title), isTrue);
      expect(token!.isCancelled, isTrue);
      inFlight.complete(StartDescriptorFetched(descriptor));
      await pumpEventQueue();
      expect(out, isA<DownloadPrepareCancelled>());
      expect(sink.requests, isEmpty);
      expect(calls, 2);
    });

    test('before preparing (the first call) it does nothing', () async {
      final first = Completer<StartDescriptorResult>();
      descriptors.handler = (_) => first.future;
      final out = start();
      await pumpEventQueue();
      expect(enqueuer.cancelPreparing(_title), isFalse);
      first.complete(StartDescriptorFetched(descriptor));
      expect(await out, isA<DownloadStarted>());
    });

    test('through the controller: Download is offered again', () async {
      script = [_limited30];
      final controller = _freeController(clock, enqueuer);
      addTearDown(controller.dispose);
      await controller.load();
      final ready = controller.state;
      expect(
        ready,
        isA<AcquisitionReady>().having(
          (s) => s.decision.action,
          'action',
          isA<DownloadFreeAction>(),
        ),
      );
      final started = controller.startDownload();
      await pumpEventQueue();
      expect(
        controller.state,
        isA<AcquisitionDownload>()
            .having((s) => s.outcome, 'outcome', isA<DownloadPreparing>())
            .having((s) => s.message, 'message', 'Preparing download'),
      );
      expect(controller.cancelPreparing(), isTrue);
      await started;
      expect(controller.state, isA<AcquisitionEntitled>());
      clock.advance(const Duration(hours: 1));
      await pumpEventQueue();
      expect(descriptors.calls, 1);
    });
  });

  test(
    'cap: after 30 minutes of rate limits, too long and no more calls',
    () async {
      script = [_limited30];
      DownloadStartOutcome? out;
      unawaited(start().then((o) => out = o));
      await pumpEventQueue();
      for (var i = 0; i < 59; i++) {
        clock.advance(seconds(30));
        await pumpEventQueue();
      }
      // Calls at 0, 30 s, ..., 29:30; none at 30:00.
      expect(descriptors.calls, 60);
      expect(out, isNull);
      clock.advance(seconds(30));
      await pumpEventQueue();
      expect(out, isA<DownloadPrepareTooLong>());
      expect(descriptors.calls, 60);
      expect(callTimes.last, DateTime.utc(2026).add(seconds(29 * 60 + 30)));
      expect(enqueuer.statusOf(_title), isA<DownloadPrepareTooLong>());
      expect(sink.requests, isEmpty);
      expect(
        AcquisitionDownload(out!, pluginName: 'LibriVox').message,
        'This is taking longer than usual',
      );
      clock.advance(const Duration(hours: 1));
      await pumpEventQueue();
      expect(descriptors.calls, 60);
      expect(clock.pendingTimers, 0);
    },
  );

  test('cap: the last wait ends at the cap, not after it', () async {
    script = [
      const StartDescriptorFailed('rate-limited', retryAfterSeconds: 120),
    ];
    DownloadStartOutcome? out;
    unawaited(start().then((o) => out = o));
    for (var i = 0; i < 15; i++) {
      await pumpEventQueue();
      clock.advance(seconds(120));
    }
    await pumpEventQueue();
    // Calls at 0, 2, ..., 28 min; the 15th wait ends at 30:00 without a call.
    expect(descriptors.calls, 15);
    expect(out, isA<DownloadPrepareTooLong>());
  });

  test('Try again after too long starts a fresh cap', () async {
    script = [_limited30];
    unawaited(start());
    await pumpEventQueue();
    for (var i = 0; i < 60; i++) {
      clock.advance(seconds(30));
      await pumpEventQueue();
    }
    expect(enqueuer.statusOf(_title), isA<DownloadPrepareTooLong>());
    script = [StartDescriptorFetched(descriptor)];
    expect(await start(), isA<DownloadStarted>());
    expect(descriptors.calls, 61);
  });

  test('no retry time: ends as today, called once', () async {
    script = [const StartDescriptorFailed('rate-limited')];
    final out = await start();
    expect(out, isA<DownloadWillRetry>());
    expect((out as DownloadWillRetry).code, 'rate-limited');
    expect(descriptors.calls, 1);
    expect(clock.pendingTimers, 0);
    final shown = AcquisitionDownload(out, pluginName: 'LibriVox');
    expect(shown.message, contains('Download will retry'));
    expect(shown.actionLabel, 'Download now');
  });

  test('another failure while preparing ends the wait with that '
      'failure', () async {
    script = [_limited30, const StartDescriptorFailed('network')];
    DownloadStartOutcome? out;
    unawaited(start().then((o) => out = o));
    await pumpEventQueue();
    clock.advance(seconds(30));
    await pumpEventQueue();
    expect(out, isA<DownloadWillRetry>());
    expect((out! as DownloadWillRetry).code, 'network');
    clock.advance(const Duration(hours: 1));
    await pumpEventQueue();
    expect(descriptors.calls, 2);
  });

  test('a second tap while preparing joins the same start', () async {
    script = [_limited30, StartDescriptorFetched(descriptor)];
    final a = start();
    await pumpEventQueue();
    final b = start();
    clock.advance(seconds(30));
    expect(identical(await a, await b), isTrue);
    expect(descriptors.calls, 2);
  });

  test('restart: nothing is kept, no call until the user starts', () async {
    script = [_limited30];
    unawaited(start());
    await pumpEventQueue();
    expect(enqueuer.statusOf(_title), isA<DownloadPreparing>());

    // The process dies: its timers die with it; a new enqueuer starts.
    clock.cancelAllTimers();
    enqueuer.dispose();
    enqueuer = make();
    final before = descriptors.calls;
    expect(enqueuer.statusOf(_title), isNull);
    clock.advance(const Duration(hours: 2));
    await pumpEventQueue();
    expect(descriptors.calls, before);
    expect(sink.requests, isEmpty);

    script = [StartDescriptorFetched(descriptor)];
    expect(await start(), isA<DownloadStarted>());
    expect(descriptors.calls, before + 1);
  });

  test('dispose stops a preparing wait', () async {
    script = [_limited30];
    final out = start();
    await pumpEventQueue();
    enqueuer.dispose();
    expect(await out, isA<DownloadPrepareCancelled>());
    clock.advance(const Duration(hours: 1));
    await pumpEventQueue();
    expect(descriptors.calls, 1);
  });
}

Duration seconds(int s) => Duration(seconds: s);

/// The book screen's controller of a free title (LibriVox has no account).
AcquisitionController _freeController(FakeClock clock, DownloadStarter d) {
  final audit = InMemoryAcquisitionAuditStore(
    redact: (_, text) => text,
    newId: () => 'attempt-1',
    clock: clock.now,
  );
  final entitlement = FakeEntitlementPort(
    (_) async => const EntitlementVerified(),
  );
  return AcquisitionController(
    title: _title,
    header: const AcquisitionHeader(title: 'Beacon Second Reader'),
    details: FakeDetailsPort.returning(
      const AcquisitionDetails(methods: ['free']),
    ),
    account: FakeAccountPort.returning(
      AccountSnapshot(
        account: const AcquisitionAccount.none(),
        updatedAt: clock.now(),
      ),
    ),
    library: FakeLibraryLookup(),
    connectivity: FakeConnectivity(),
    clock: clock,
    audit: audit,
    acquirer: FakeAcquirePort.answering(const AcquireAccepted(pending: false)),
    entitlement: entitlement,
    pending: PendingAcquisitions(
      entitlement: entitlement,
      connectivity: FakeConnectivity(),
      clock: clock,
      audit: audit,
    ),
    signIn: FakeSignInPort(),
    downloads: d,
  );
}

/// A [DownloadDescriptorPort] that sees the call's [CancelToken].
final class _TokenPort implements DownloadDescriptorPort {
  _TokenPort(this._handler);

  final Future<StartDescriptorResult> Function(CancelToken cancel) _handler;

  @override
  Future<StartDescriptorResult> fetch(PluginTitle title, CancelToken cancel) =>
      _handler(cancel);
}
