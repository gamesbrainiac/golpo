import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/contract_testing.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

const _a = BackendSource('/books/x/a.mp3');
const _b = BackendSource('/books/x/b.mp3');
const _c = BackendSource('/books/x/c.mp3');

Duration _s(int s) => Duration(seconds: s);

void main() {
  late FakeClock clock;
  late FakeAudioBackend backend;

  FakeAudioBackend make({
    Map<String, Duration> durations = const {},
    Set<String> missing = const {},
  }) => backend = FakeAudioBackend(
    clock = FakeClock(),
    durations: {
      _a.location: _s(10),
      _b.location: _s(20),
      _c.location: _s(30),
      ...durations,
    },
    missingLocations: missing,
  );

  audioBackendContract(
    'FakeAudioBackend',
    make,
    sources: const [_a, _b],
    elapse: (d) async => clock.advance(d),
  );

  updatableAudioBackendContract(
    'FakeAudioBackend',
    () => make(durations: {'/moved/a.mp3': _s(10), '/moved/b.mp3': _s(20)}),
    sources: const [_a, _b],
    moved: const [BackendSource('/moved/a.mp3'), BackendSource('/moved/b.mp3')],
    elapse: (d) async => clock.advance(d),
  );

  group('FakeAudioBackend simulation', () {
    late List<BackendStatus> statuses;
    late List<int> indexes;
    late List<BackendError> errors;
    late List<FileDuration> durations;

    void listen() {
      statuses = [];
      indexes = [];
      errors = [];
      durations = [];
      backend.statuses.listen(statuses.add);
      backend.currentIndexes.listen(indexes.add);
      backend.errors.listen(errors.add);
      backend.durations.listen(durations.add);
    }

    test('position scales with speed', () async {
      make();
      await backend.load([_a]);
      await backend.setSpeed(2.0);
      await backend.play();
      clock.advance(_s(3));
      expect(backend.position, _s(6));
      await backend.setSpeed(0.5);
      clock.advance(_s(2));
      expect(backend.position, _s(7));
    });

    test('hands over to the next file and keeps the spare time', () async {
      make();
      listen();
      await backend.load([_a, _b, _c]);
      await backend.play();
      clock.advance(_s(12));
      expect(backend.currentIndex, 1);
      expect(backend.position, _s(2));
      expect(indexes, [0, 1]);
      clock.advance(_s(20));
      expect(backend.currentIndex, 2);
      expect(backend.position, _s(2));
    });

    test('hand-over lands exactly at the boundary at high speed', () async {
      make();
      await backend.load([_a, _b]);
      await backend.setSpeed(4.0);
      await backend.play();
      clock.advance(const Duration(milliseconds: 2500));
      expect(backend.currentIndex, 1);
      expect(backend.position, Duration.zero);
    });

    test('completes after the last file and stops sounding', () async {
      make();
      listen();
      await backend.load([_a, _b]);
      await backend.play();
      clock.advance(_s(100));
      expect(backend.status, const BackendStatus(BackendPhase.completed));
      expect(backend.position, _s(20));
      expect(clock.pendingTimers, 0);
      statuses.clear();
      await backend.play();
      expect(statuses, isEmpty);
      await backend.seek(0, _s(1));
      expect(backend.status, const BackendStatus(BackendPhase.ready));
    });

    test('positions are emitted on the tick while playing only', () async {
      make();
      await backend.load([_a]);
      final seen = <Duration>[];
      backend.positions.listen(seen.add);
      clock.advance(_s(1));
      expect(seen, isEmpty);
      await backend.play();
      clock.advance(_s(1));
      expect(seen.length, 5);
      expect(seen.last, _s(1));
    });

    test('a corrected duration moves the hand-over', () async {
      make();
      listen();
      await backend.load([_a, _b]);
      backend.reportDuration(0, _s(6));
      expect(durations.last, FileDuration(0, _s(6)));
      await backend.play();
      clock.advance(_s(7));
      expect(backend.currentIndex, 1);
      expect(backend.position, _s(1));
    });

    test('buffering holds the position and keeps the play intent', () async {
      make();
      await backend.load([_a]);
      await backend.play();
      clock.advance(_s(2));
      backend.simulateBuffering(true);
      expect(
        backend.status,
        const BackendStatus(BackendPhase.buffering, playing: true),
      );
      clock.advance(_s(5));
      expect(backend.position, _s(2));
      backend.simulateBuffering(false);
      clock.advance(_s(1));
      expect(backend.position, _s(3));
    });

    test('a missing file fails on load and on hand-over', () async {
      make(missing: {_b.location});
      listen();
      await backend.load([_b, _a]);
      expect(backend.status, const BackendStatus(BackendPhase.failed));
      expect(errors.single.kind, BackendErrorKind.fileMissing);
      expect(errors.single.fileIndex, 0);
      await backend.seek(1, Duration.zero);
      expect(backend.status, const BackendStatus(BackendPhase.ready));
      errors.clear();
      await backend.load([_a, _b]);
      await backend.play();
      clock.advance(_s(11));
      expect(backend.status, const BackendStatus(BackendPhase.failed));
      expect(errors.single.fileIndex, 1);
      expect(backend.currentIndex, 1);
    });

    test('injected errors fail the backend; seek retries', () async {
      make();
      listen();
      await backend.load([_a]);
      await backend.play();
      clock.advance(_s(2));
      backend.injectError(const BackendError(BackendErrorKind.interrupted));
      expect(errors.single.kind, BackendErrorKind.interrupted);
      expect(backend.status, const BackendStatus(BackendPhase.failed));
      clock.advance(_s(5));
      expect(backend.position, _s(2));
      await backend.seek(0, _s(2));
      expect(backend.status, const BackendStatus(BackendPhase.ready));
    });

    test('speed and volume survive a new load', () async {
      make();
      await backend.setSpeed(1.5);
      await backend.setVolume(0.4);
      await backend.load([_a]);
      expect(backend.speed, 1.5);
      expect(backend.volume, 0.4);
    });

    test('every call is recorded in order', () async {
      make();
      await backend.load([_a], position: _s(1));
      await backend.play();
      await backend.seek(0, _s(4));
      await backend.pause();
      expect(backend.calls.map((c) => c.name), [
        'load',
        'play',
        'seek',
        'pause',
      ]);
      expect(
        backend.callsNamed('seek').single,
        BackendCall('seek', [0, _s(4)]),
      );
    });

    test('boost needs a larger maxVolume', () async {
      backend = FakeAudioBackend(FakeClock(), maxVolume: 2.0);
      await backend.setVolume(1.8);
      expect(backend.volume, 1.8);
    });
  });

  group('FakeAudioBackend gate', () {
    test('without a gate calls take effect synchronously', () {
      make();
      unawaited(backend.load([_a, _b]));
      expect(backend.status.phase, BackendPhase.ready);
      expect(backend.maxCallsInFlight, 1);
      expect(backend.callsInFlight, 0);
    });

    test('a gated call is recorded at once and applied on release', () async {
      make();
      await backend.load([_a, _b]);
      final release = Completer<void>();
      backend.gate = (call) =>
          call.name == 'seek' ? release.future : Future.value();
      var done = false;
      final seek = backend.seek(1, _s(5)).then((_) => done = true);
      await pumpEventQueue();
      expect(backend.calls.last, BackendCall('seek', [1, _s(5)]));
      expect(backend.currentIndex, 0);
      expect(backend.callsInFlight, 1);
      expect(done, isFalse);
      final play = backend.play();
      await pumpEventQueue();
      expect(backend.maxCallsInFlight, 2);
      release.complete();
      await Future.wait([seek, play]);
      expect(backend.currentIndex, 1);
      expect(backend.position, _s(5));
      expect(backend.callsInFlight, 0);
    });

    test('argument errors are thrown before the gate', () async {
      make();
      backend.gate = (_) => Completer<void>().future;
      await expectLater(backend.load([]), throwsArgumentError);
      expect(backend.callsInFlight, 0);
    });
  });
}
