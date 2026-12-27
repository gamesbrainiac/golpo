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
import '../support/prepare_world.dart';

const _title = PluginTitle(
  pluginId: 'org.golpo.librivox',
  pluginName: 'LibriVox',
  sourceId: 'beacon-second-reader',
);

const _limited30 = StartDescriptorFailed('rate-limited', retryAfterSeconds: 30);

void main() {
  _storedEntryTests();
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
    generations: FakePluginGenerations(),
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

/// The preparing entry in the download queue (task 7.4, design D15): the
/// download step over a real queue (manager, in-memory database) on a fake
/// clock.
void _storedEntryTests() {
  group('as a queue entry', () {
    late PrepareWorld w;

    setUp(() {
      w = PrepareWorld('LibriVox');
      addTearDown(w.close);
    });

    const premiumize = PreparingDetail(
      provider: 'Premiumize',
      progress: 0.42,
      stage: PreparingStage.fetching,
    );

    Future<void> startPreparing([PreparingDetail? detail]) async {
      w.answer = StartDescriptorFailed(
        'rate-limited',
        retryAfterSeconds: 30,
        pluginHasAccount: false,
        preparing: detail,
      );
      unawaited(w.start());
      await w.pump();
    }

    test(
      'the first preparing answer creates the entry with its detail',
      () async {
        await startPreparing(premiumize);
        final entry = await w.requireEntry();
        expect(entry.state, DownloadEntryState.preparing);
        expect(entry.enqueuedAt, w.clock.now());
        expect(entry.title, 'Beacon Second Reader');
        expect(await w.rig.store.files(entry.id), isEmpty);
        expect(PreparingMetadata.decode(entry.metadataJson), premiumize);
        expect(w.port.calls, 1);
      },
    );

    test('a failure of the FIRST call creates no entry', () async {
      w.answer = const StartDescriptorFailed(
        'network',
        pluginHasAccount: false,
      );
      final outcome = await w.start();
      expect(outcome, isA<DownloadNeedsPluginSettings>());
      expect(await w.entry(), isNull);
    });

    test(
      'a figure that falls is not shown (7.6): 0, 0.99, 0.28, 0.57',
      () async {
        StartDescriptorFailed at(double p) => StartDescriptorFailed(
          'rate-limited',
          retryAfterSeconds: 30,
          pluginHasAccount: false,
          preparing: PreparingDetail(
            provider: 'Premiumize',
            progress: p,
            stage: PreparingStage.fetching,
          ),
        );
        Future<int?> shown() async {
          final status = w.enqueuer.statusOf(w.title) as DownloadPreparing;
          final kept = PreparingMetadata.decode(
            (await w.requireEntry()).metadataJson,
          );
          // What the row reads (the kept detail) is what the book page reads.
          expect(status.preparing, kept);
          expect(kept?.provider, 'Premiumize');
          return kept?.percent;
        }

        w.answer = at(0);
        unawaited(w.start());
        await w.pump();
        final seen = <int?>[await shown()];
        for (final p in [0.99, 0.28, 0.575]) {
          w.answer = at(p);
          await w.pass(const Duration(seconds: 30));
          seen.add(await shown());
        }
        // The 0.28 is NOT held at 99 and not shown after it: no figure for
        // that poll; the next, higher one is the real figure again.
        expect(seen, [0, 99, null, 57]);
      },
    );

    test('each poll updates the kept detail, not the entry', () async {
      await startPreparing(premiumize);
      final first = await w.requireEntry();
      w.answer = const StartDescriptorFailed(
        'rate-limited',
        retryAfterSeconds: 30,
        pluginHasAccount: false,
        preparing: PreparingDetail(provider: 'Premiumize', progress: 0.6),
      );
      await w.pass(const Duration(seconds: 30));
      final next = await w.requireEntry();
      expect(next.id, first.id);
      expect(next.enqueuedAt, first.enqueuedAt);
      expect(PreparingMetadata.decode(next.metadataJson)?.percent, 60);
      final status = w.enqueuer.statusOf(w.title) as DownloadPreparing;
      expect(status.preparing?.percent, 60);
      // An answer without a detail clears the old one: nothing stale.
      w.answer = const StartDescriptorFailed(
        'rate-limited',
        retryAfterSeconds: 30,
        pluginHasAccount: false,
      );
      await w.pass(const Duration(seconds: 30));
      expect(
        PreparingMetadata.decode((await w.requireEntry()).metadataJson),
        isNull,
      );
    });

    group('a fetch that stops part way (task 7.9)', () {
      const stopped = PreparingDetail(
        provider: 'TorBox',
        progress: 0.936085,
        stage: PreparingStage.queued,
      );
      StartDescriptorFailed answer(double p, PreparingStage stage) =>
          StartDescriptorFailed(
            'rate-limited',
            retryAfterSeconds: 30,
            pluginHasAccount: false,
            preparing: PreparingDetail(
              provider: 'TorBox',
              progress: p,
              stage: stage,
            ),
          );
      Future<bool> still() async {
        final entry = PreparingEntry.of(await w.requireEntry());
        final status = w.enqueuer.statusOf(w.title)! as DownloadPreparing;
        // The book screen and the Downloads row read the same moment.
        expect(status.figureSince, entry.figureSince);
        return preparingStandsStill(
          entry.detail,
          figureSince: entry.figureSince,
          now: w.clock.now(),
        );
      }

      test('stands still after 5 minutes with the same percent', () async {
        await startPreparing(stopped);
        expect(await still(), isFalse);
        await w.pass(const Duration(minutes: 4, seconds: 30));
        expect(await still(), isFalse);
        final calls = w.port.calls;
        await w.pass(const Duration(seconds: 30));
        expect(await still(), isTrue);
        // The polls go on: it can recover.
        expect(w.port.calls, calls + 1);
        w.answer = answer(0.96, PreparingStage.fetching);
        await w.pass(const Duration(seconds: 30));
        expect(await still(), isFalse);
      });

      test('a change of the state word alone is no change', () async {
        await startPreparing(stopped);
        for (var i = 0; i < 10; i++) {
          w.answer = answer(
            0.936085,
            i.isEven ? PreparingStage.fetching : PreparingStage.queued,
          );
          await w.pass(const Duration(seconds: 30));
        }
        expect(await still(), isTrue);
      });

      test('a stopped fetch keeps a figure that is lower', () async {
        await startPreparing(premiumize);
        w.answer = answer(0.4, PreparingStage.queued);
        await w.pass(const Duration(seconds: 30));
        final entry = PreparingEntry.of(await w.requireEntry());
        expect(entry.detail?.percent, 40);
      });

      test('the 30 minutes still end it, and Try again keeps the time of the '
          'last change', () async {
        await startPreparing(stopped);
        final since = PreparingEntry.of(await w.requireEntry()).figureSince;
        expect(since, isNotNull);
        await w.pass(
          const Duration(minutes: 31),
          step: const Duration(seconds: 30),
        );
        final ended = await w.requireEntry();
        expect(ended.state, DownloadEntryState.needsAttention);
        expect(ended.stateReason, prepareTooLongReason);
        expect(ended.attentionFix, PluginSettingsAttentionFix.retryAndSettings);
        await w.manager.retry(ended.id);
        await w.pump();
        final again = PreparingEntry.of(await w.requireEntry());
        expect(again.isPreparing, isTrue);
        expect(again.figureSince, since);
        expect(await still(), isTrue);
      });
    });

    test('the descriptor joins the same entry: no duplicate, no gap', () async {
      await startPreparing(premiumize);
      final before = await w.requireEntry();
      final seen = <DownloadEntryState?>[];
      final sub = w.manager.changes.listen(
        (_) async => seen.add((await w.entry())?.state),
      );
      addTearDown(sub.cancel);
      w.answer = StartDescriptorFetched(
        DownloadManagerRig.descriptor(sizes: [1000, 1000]),
      );
      await w.pass(const Duration(seconds: 30));
      final after = await w.requireEntry();
      expect(after.id, before.id);
      expect(after.bookId, before.bookId);
      expect(after.state, isNot(DownloadEntryState.preparing));
      expect(await w.rig.store.files(after.id), hasLength(2));
      expect(await w.entriesOfTitle(), 1);
      expect(seen, isNot(contains(null)), reason: 'never absent in between');
      expect(w.enqueuer.statusOf(w.title), isA<DownloadStarted>());
    });

    test('a second tap creates nothing and starts no second poll', () async {
      await startPreparing(premiumize);
      final calls = w.port.calls;
      final again = w.start();
      await w.pump();
      expect(w.port.calls, calls);
      expect(await w.entriesOfTitle(), 1);
      expect(w.clock.pendingTimers, 1);
      // Both taps end together, with the one wait.
      w.answer = StartDescriptorFetched(
        DownloadManagerRig.descriptor(sizes: [1000]),
      );
      await w.pass(const Duration(seconds: 30));
      expect(await again, isA<DownloadStarted>());
    });

    test('Cancel removes the entry and no further call is made', () async {
      await startPreparing(premiumize);
      expect(w.enqueuer.cancelPreparing(w.title), isTrue);
      await w.pump();
      final calls = w.port.calls;
      await w.pass(
        const Duration(minutes: 5),
        step: const Duration(seconds: 30),
      );
      expect(w.port.calls, calls);
      expect(await w.entry(), isNull);
      expect(w.enqueuer.statusOf(w.title), isNull);
    });

    test('Cancel in the Downloads tab (the manager) ends the poll', () async {
      await startPreparing(premiumize);
      final entry = await w.requireEntry();
      expect(await w.manager.cancel(entry.id), isA<ControlDone>());
      await w.pump();
      final calls = w.port.calls;
      await w.pass(
        const Duration(minutes: 5),
        step: const Duration(seconds: 30),
      );
      expect(w.port.calls, calls);
      expect(w.enqueuer.statusOf(w.title), isNull);
    });

    test('the 30 minutes: needs attention, then Try again', () async {
      await startPreparing();
      final first = await w.requireEntry();
      await w.pass(
        const Duration(minutes: 31),
        step: const Duration(seconds: 120),
      );
      final stopped = await w.requireEntry();
      expect(stopped.state, DownloadEntryState.needsAttention);
      expect(stopped.stateReason, prepareTooLongReason);
      expect(stopped.attentionFix, PluginSettingsAttentionFix.retryAndSettings);
      expect(w.clock.pendingTimers, 0);
      // "Try again" (the tab's retry): preparing again with a fresh cap, one
      // call at once.
      w.markCalls();
      expect(await w.manager.retry(stopped.id), isA<ControlDone>());
      await w.pump();
      final again = await w.requireEntry();
      expect(again.id, first.id);
      expect(again.state, DownloadEntryState.preparing);
      expect(again.enqueuedAt, w.clock.now());
      expect(w.port.calls, w.callsMark + 1);
      await w.pass(
        const Duration(minutes: 29),
        step: const Duration(seconds: 120),
      );
      expect((await w.requireEntry()).state, DownloadEntryState.preparing);
    });

    test('a second tap on a stopped entry is "Try again" too', () async {
      await startPreparing();
      await w.pass(
        const Duration(minutes: 31),
        step: const Duration(seconds: 120),
      );
      w.markCalls();
      unawaited(w.start());
      await w.pump();
      expect((await w.requireEntry()).state, DownloadEntryState.preparing);
      expect(w.port.calls, w.callsMark + 1);
      expect(await w.entriesOfTitle(), 1);
    });

    test(
      'another failure: needs attention with the plugin settings fixes',
      () async {
        await startPreparing(premiumize);
        w.answer = const StartDescriptorFailed(
          'network',
          pluginHasAccount: false,
        );
        await w.pass(const Duration(seconds: 30));
        final entry = await w.requireEntry();
        expect(entry.state, DownloadEntryState.needsAttention);
        expect(entry.attentionFix, PluginSettingsAttentionFix.retryAndSettings);
        expect(entry.stateReason, 'plugin-settings-network');
        expect(
          w.enqueuer.statusOf(w.title),
          isA<DownloadNeedsPluginSettings>(),
        );
      },
    );

    test('a plugin with an account: the generic retry fix', () async {
      await startPreparing();
      w.answer = const StartDescriptorFailed('network');
      await w.pass(const Duration(seconds: 30));
      final entry = await w.requireEntry();
      expect(entry.state, DownloadEntryState.needsAttention);
      expect(entry.attentionFix, DownloadManager.retryFix);
      expect(entry.stateReason, 'network');
    });

    test('a refused descriptor leaves no entry', () async {
      await startPreparing();
      w.answer = StartDescriptorFetched(DownloadDescriptor(files: const []));
      await w.pass(const Duration(seconds: 30));
      expect(await w.entry(), isNull);
      expect(w.enqueuer.statusOf(w.title), isA<DownloadDescriptorRejected>());
    });

    test('offline: no call, the first poll as soon as it is back', () async {
      await startPreparing(premiumize);
      expect(w.port.calls, 1);
      w.rig.connectivity.kind = NetworkKind.offline;
      await w.pass(
        const Duration(minutes: 3),
        step: const Duration(seconds: 30),
      );
      expect(w.port.calls, 1);
      // The cap keeps counting; the entry is still preparing.
      expect((await w.requireEntry()).state, DownloadEntryState.preparing);
      w.rig.connectivity.kind = NetworkKind.wifi;
      await w.pump();
      expect(w.port.calls, 2);
    });

    test('Wi-Fi only on cellular: polls go out, the transfer waits', () async {
      expect(w.rig.networkSettings.wifiOnly, isTrue);
      w.rig.connectivity.kind = NetworkKind.cellular;
      await startPreparing(premiumize);
      await w.pass(
        const Duration(seconds: 90),
        step: const Duration(seconds: 30),
      );
      expect(w.port.calls, 4);
      w.answer = StartDescriptorFetched(
        DownloadManagerRig.descriptor(sizes: [1000]),
      );
      await w.pass(const Duration(seconds: 30));
      final entry = await w.requireEntry();
      expect(entry.state, DownloadEntryState.waiting);
      expect(entry.stateReason, WaitingReason.wifi.code);
      expect(w.rig.engine.started, isEmpty);
    });

    test('the detail never reaches the activity of the app', () async {
      // The kept detail is plain data in the entry; its debug text carries
      // no provider label, so a stray print cannot leak it.
      expect(premiumize.toString(), isNot(contains('Premiumize')));
      await startPreparing(premiumize);
      expect(
        (await w.requireEntry()).toString(),
        isNot(contains('Premiumize')),
      );
    });
  });
}
