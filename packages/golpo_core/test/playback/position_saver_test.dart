@Tags(['playback-engine'])
library;

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

Duration _s(num s) => Duration(microseconds: (s * 1000000).round());
const _a = 'a';
const _b = 'b';
const _hourMs = 3600 * 1000;

/// A [FakePlaybackStore] (positions durable only at flush) that logs every
/// call in order and can hold position writes and flushes.
final class RecordingStore implements PlaybackStore {
  RecordingStore(FakeClock clock)
    : inner = FakePlaybackStore(clock, {
        _a: _hourMs,
        _b: _hourMs,
      }, deferPositions: true);

  final FakePlaybackStore inner;

  /// Every call: `save a 5000`, `pause a`, `flush`, ...
  final List<String> log = [];

  /// Held calls, completed by the test.
  final List<Completer<void>> held = [];
  bool holdSaves = false;
  bool holdFlushes = false;
  bool failing = false;

  Future<void> _gate(bool hold) async {
    if (!hold) return;
    final c = Completer<void>();
    held.add(c);
    await c.future;
  }

  Future<void> releaseAll() async {
    while (held.isNotEmpty) {
      held.removeAt(0).complete();
      await pumpEventQueue();
    }
  }

  List<String> get saves => [
    for (final l in log)
      if (l.startsWith('save')) l,
  ];

  @override
  Future<SavedPlayback?> load(String bookId) => inner.load(bookId);

  @override
  Future<void> savePosition(
    String bookId,
    int positionMs, {
    List<PlayedSpan> played = const [],
  }) async {
    log.add('save $bookId $positionMs');
    await _gate(holdSaves);
    if (failing) throw StateError('disk full');
    await inner.savePosition(bookId, positionMs, played: played);
  }

  @override
  Future<void> flush() async {
    log.add('flush');
    await _gate(holdFlushes);
    await inner.flush();
    log.add('flushed');
  }

  @override
  Future<void> recordPause(String bookId) async {
    log.add('pause $bookId');
    await inner.recordPause(bookId);
  }

  @override
  Future<void> recordPlayed(String bookId) => inner.recordPlayed(bookId);

  @override
  Future<void> setSpeed(String bookId, double? speed) =>
      inner.setSpeed(bookId, speed);

  @override
  Future<void> markFinished(String bookId) => inner.markFinished(bookId);

  @override
  Future<void> markUnfinished(String bookId) => inner.markUnfinished(bookId);

  @override
  Future<String?> lastPlayedBookId() => inner.lastPlayedBookId();
}

/// A saver on a fake clock whose "audio" advances with the clock at [speed]
/// while playing; the refresh hook reports it like the engine does.
final class SaverRig {
  SaverRig() {
    store = RecordingStore(clock);
    saver = PositionSaver(store: store, clock: clock, refresh: refresh);
  }

  final clock = FakeClock();
  late final RecordingStore store;
  late final PositionSaver saver;
  String book = _a;
  int gen = 1;
  double speed = 1;
  bool audioRunning = false;
  Duration _base = Duration.zero;
  DateTime _since = DateTime.utc(2026);

  Duration get audio => audioRunning
      ? _base +
            Duration(
              microseconds:
                  (clock.now().difference(_since).inMicroseconds * speed)
                      .round(),
            )
      : _base;

  void refresh() => saver.update(book, gen, audio);

  void open(String id, int generation, [Duration at = Duration.zero]) {
    book = id;
    gen = generation;
    _base = at;
    audioRunning = false;
    saver.begin(id, generation, at);
  }

  void play([double at = 1]) {
    _base = audio;
    _since = clock.now();
    speed = at;
    audioRunning = true;
    saver.playing(book, gen, speed: at);
  }

  void setSpeed(double next) {
    _base = audio;
    _since = clock.now();
    speed = next;
    refresh();
    saver.playing(book, gen, speed: next);
  }

  Future<void> stop(SaveTrigger trigger) {
    _base = audio;
    audioRunning = false;
    refresh();
    return saver.stop(book, gen, trigger);
  }

  Future<void> advance(Duration d) async {
    clock.advance(d);
    await pumpEventQueue();
  }
}

void main() {
  group('PositionSaver cadence', () {
    test('the period is the interval of audio, capped at the interval', () {
      const i = Duration(seconds: 5);
      expect(PositionSaver.periodFor(i, 1), i);
      expect(PositionSaver.periodFor(i, 2), _s(2.5));
      expect(PositionSaver.periodFor(i, 4), _s(1.25));
      expect(PositionSaver.periodFor(i, 0.5), i);
      expect(
        () => PositionSaver(
          store: RecordingStore(FakeClock()),
          clock: FakeClock(),
          interval: Duration.zero,
        ),
        throwsArgumentError,
      );
    });

    for (final (speed, wall, audioMs) in [
      (1.0, 5.0, 5000),
      (2.0, 2.5, 5000),
      (0.5, 5.0, 2500),
    ]) {
      test('at ${speed}x saves every ${wall}s of wall time', () async {
        final rig = SaverRig()..open(_a, 1);
        rig.play(speed);
        await rig.advance(_s(wall) - _s(0.001));
        expect(rig.store.saves, isEmpty);
        await rig.advance(_s(0.001));
        expect(rig.store.saves, ['save a $audioMs']);
        for (var k = 0; k < 3; k++) {
          await rig.advance(_s(wall));
        }
        expect(rig.store.saves, [
          for (var k = 1; k <= 4; k++) 'save a ${audioMs * k}',
        ]);
        // Every periodic save is durable: a flush follows it.
        expect(rig.store.inner.durablePositions[_a], audioMs * 4);
        // Never more than 5 s of audio behind, at any moment.
        for (var t = 0; t < 40; t++) {
          await rig.advance(_s(0.37));
          final behind =
              rig.audio.inMilliseconds - rig.store.inner.durablePositions[_a]!;
          expect(behind, inInclusiveRange(0, 5000));
        }
      });
    }

    test('a speed change while playing saves at once and restarts', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.play();
      await rig.advance(_s(4.9));
      rig.setSpeed(2);
      await pumpEventQueue();
      expect(rig.store.saves, ['save a 4900']);
      await rig.advance(_s(2.5));
      expect(rig.store.saves.last, 'save a 9900');
      // The same speed again changes nothing.
      rig.saver.playing(_a, 1, speed: 2);
      await pumpEventQueue();
      expect(rig.store.saves, hasLength(2));
    });

    test('no periodic write or flush when nothing changed', () async {
      final rig = SaverRig()..open(_a, 1, _s(10));
      rig.play();
      rig.audioRunning = false; // Stalled: buffering keeps the play state.
      final flushes = rig.store.log.where((l) => l == 'flush').length;
      await rig.advance(_s(30));
      expect(rig.store.saves, isEmpty);
      expect(rig.store.log.where((l) => l == 'flush'), hasLength(flushes));
    });

    test('stops with playback and starts no timer while paused', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.play();
      await rig.advance(_s(3));
      await rig.stop(SaveTrigger.pause);
      expect(rig.clock.pendingTimers, 0);
      final n = rig.store.log.length;
      await rig.advance(_s(60));
      expect(rig.store.log, hasLength(n));
    });
  });

  group('PositionSaver event saves', () {
    test('pause writes the position, records the pause and flushes', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.play();
      await rig.advance(_s(3));
      rig.store.log.clear();
      await rig.stop(SaveTrigger.pause);
      expect(rig.store.log, ['save a 3000', 'pause a', 'flush', 'flushed']);
      expect(rig.store.inner.durablePositions[_a], 3000);
      expect((await rig.store.load(_a))!.lastPauseAt, rig.clock.now());
    });

    test('end of book and error save without recording a pause', () async {
      for (final trigger in [SaveTrigger.endOfBook, SaveTrigger.error]) {
        final rig = SaverRig()..open(_a, 1);
        rig.play();
        await rig.advance(_s(2));
        rig.store.log.clear();
        await rig.stop(trigger);
        expect(rig.store.log, ['save a 2000', 'flush', 'flushed']);
      }
    });

    test('seek, chapter change and lifecycle saves while paused', () async {
      for (final trigger in [
        SaveTrigger.seek,
        SaveTrigger.chapterChange,
        SaveTrigger.appPaused,
        SaveTrigger.appDetached,
      ]) {
        final rig = SaverRig()..open(_a, 1);
        rig.saver.update(_a, 1, _s(42));
        await rig.saver.save(_a, 1, trigger);
        expect(rig.store.log, ['save a 42000', 'flush', 'flushed']);
        expect(rig.store.inner.durablePositions[_a], 42000);
      }
    });

    test('a save while playing also records the crash marker', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.play();
      expect(rig.store.log, ['pause a'], reason: 'marker at start');
      await rig.advance(_s(1));
      rig.store.log.clear();
      rig.refresh();
      await rig.saver.save(_a, 1, SaveTrigger.seek);
      expect(rig.store.log, ['save a 1000', 'pause a', 'flush', 'flushed']);
    });

    test('a book switch and dispose save the newest position', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.play();
      await rig.advance(_s(7));
      rig.refresh();
      await rig.saver.end(_a, 1, SaveTrigger.bookSwitch);
      expect(rig.store.saves, ['save a 5000', 'save a 7000']);
      expect(rig.store.log.last, 'flushed');
      expect(rig.store.log.reversed.skip(2).first, 'pause a');
      expect(rig.clock.pendingTimers, 0);
      rig.open(_b, 2, _s(1));
      rig.saver.update(_b, 2, _s(4));
      await rig.saver.end(_b, 2, SaveTrigger.dispose);
      expect(rig.store.inner.durablePositions, {_a: 7000, _b: 4000});
    });

    test('nothing changed: no position write, a pause still records', () async {
      final rig = SaverRig()..open(_a, 1, _s(9));
      rig.play();
      rig.store.log.clear();
      await rig.stop(SaveTrigger.pause);
      expect(rig.store.saves, isEmpty);
      expect(rig.store.log, ['pause a', 'flush', 'flushed']);
      rig.store.log.clear();
      // A pause while paused, unchanged: nothing at all.
      await rig.saver.save(_a, 1, SaveTrigger.pause);
      await rig.saver.save(_a, 1, SaveTrigger.seek);
      expect(rig.store.log, isEmpty);
    });

    test('the newest position wins under rapid updates', () async {
      final rig = SaverRig()..open(_a, 1);
      for (var ms = 1; ms <= 500; ms++) {
        rig.saver.update(_a, 1, Duration(milliseconds: ms));
      }
      await rig.saver.save(_a, 1, SaveTrigger.seek);
      expect(rig.store.saves, ['save a 500']);
    });

    test('queued position writes are coalesced into the newest', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.store.holdSaves = true;
      rig.saver.update(_a, 1, _s(1));
      final first = rig.saver.save(_a, 1, SaveTrigger.seek);
      await pumpEventQueue();
      // 1 s is in flight; the next ones queue behind it.
      final later = <Future<void>>[];
      for (var s = 2; s <= 6; s++) {
        rig.saver.update(_a, 1, _s(s));
        later.add(rig.saver.save(_a, 1, SaveTrigger.seek));
      }
      rig.store.holdSaves = false;
      await rig.store.releaseAll();
      await Future.wait([first, ...later]);
      expect(rig.store.saves, ['save a 1000', 'save a 6000']);
      expect(rig.store.inner.durablePositions[_a], 6000);
    });

    test('a failed write is retried by the next save', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.store.failing = true;
      rig.saver.update(_a, 1, _s(3));
      await rig.saver.save(_a, 1, SaveTrigger.seek);
      rig.store.failing = false;
      await rig.saver.save(_a, 1, SaveTrigger.seek);
      expect(rig.store.saves, ['save a 3000', 'save a 3000']);
      expect(rig.store.inner.durablePositions[_a], 3000);
    });

    test('other writes keep their order with positions', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.store.holdSaves = true;
      rig.saver.update(_a, 1, _s(3));
      unawaited(rig.saver.save(_a, 1, SaveTrigger.seek));
      final speed = rig.saver.write((s) async {
        rig.store.log.add('speed');
        await s.setSpeed(_a, 2);
      });
      await pumpEventQueue();
      expect(rig.store.log, ['save a 3000']);
      rig.store.holdSaves = false;
      await rig.store.releaseAll();
      await speed;
      expect(rig.store.log, ['save a 3000', 'flush', 'flushed', 'speed']);
    });
  });

  group('PositionSaver generations', () {
    test('no stale-book write across a switch with a save in flight', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.play();
      rig.store.holdSaves = true;
      await rig.advance(_s(5)); // Periodic save of A, held in the store.
      expect(rig.store.held, hasLength(1));
      // The engine leaves A at 6 s and opens B.
      await rig.advance(_s(1));
      rig.refresh();
      final ended = rig.saver.end(_a, 1, SaveTrigger.bookSwitch);
      rig.open(_b, 2, _s(100));
      // Late reports of A: an update, an event save, a stop.
      rig.saver.update(_a, 1, _s(999));
      await rig.saver.save(_a, 1, SaveTrigger.seek);
      await rig.saver.stop(_a, 1, SaveTrigger.pause);
      rig.saver
        ..update(_b, 2, _s(120))
        ..playing(_a, 1, speed: 3);
      final b = rig.saver.save(_b, 2, SaveTrigger.seek);
      rig.store.holdSaves = false;
      await rig.store.releaseAll();
      await Future.wait([ended, b]);
      expect(rig.store.saves, ['save a 5000', 'save a 6000', 'save b 120000']);
      expect(rig.store.inner.durablePositions, {_a: 6000, _b: 120000});
      // A's timer is gone; B is not playing, so no timer at all.
      expect(rig.clock.pendingTimers, 0);
    });

    test('a timer tick of a closed session writes nothing', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.play();
      await rig.saver.end(_a, 1, SaveTrigger.bookSwitch);
      rig.open(_a, 2, _s(30)); // The same book again, a new generation.
      rig.store.log.clear();
      await rig.advance(_s(60));
      expect(rig.store.log, isEmpty);
    });
  });

  group('PositionSaver durability', () {
    test('a save completes only after the store flush completed', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.store.holdFlushes = true;
      rig.saver.update(_a, 1, _s(8));
      var done = false;
      final saved = rig.saver
          .save(_a, 1, SaveTrigger.appPaused)
          .then((_) => done = true);
      final flushed = rig.saver.flush();
      await pumpEventQueue();
      expect(rig.store.log, ['save a 8000', 'flush']);
      expect(done, isFalse);
      expect(rig.store.inner.durablePositions[_a], isNull);
      rig.store.holdFlushes = false;
      await rig.store.releaseAll();
      await Future.wait([saved, flushed]);
      expect(done, isTrue);
      expect(rig.store.inner.durablePositions[_a], 8000);
    });

    test('flush with nothing new returns the last flush', () async {
      final rig = SaverRig()..open(_a, 1);
      await rig.saver.flush();
      expect(rig.store.log, isEmpty);
      rig.saver.update(_a, 1, _s(1));
      await rig.saver.save(_a, 1, SaveTrigger.seek);
      await rig.saver.flush();
      expect(rig.store.log.where((l) => l == 'flush'), hasLength(1));
    });

    test('dispose flushes once, is idempotent and ends everything', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.play();
      await rig.advance(_s(2));
      rig.store.holdFlushes = true;
      final first = rig.saver.dispose();
      expect(identical(rig.saver.dispose(), first), isTrue);
      var done = false;
      unawaited(first.then((_) => done = true));
      await pumpEventQueue();
      expect(done, isFalse, reason: 'waits for the store flush');
      rig.store.holdFlushes = false;
      await rig.store.releaseAll();
      await first;
      expect(rig.clock.pendingTimers, 0);
      final n = rig.store.log.length;
      rig.saver.update(_a, 1, _s(30));
      await rig.saver.save(_a, 1, SaveTrigger.appPaused);
      await rig.saver.write((s) => s.setSpeed(_a, 2));
      await rig.advance(_s(30));
      expect(rig.store.log, hasLength(n));
    });

    test('a lifecycle save while playing keeps the cadence going', () async {
      final rig = SaverRig()..open(_a, 1);
      rig.play();
      await rig.advance(_s(3));
      rig.refresh();
      rig.store.log.clear();
      await rig.saver.save(_a, 1, SaveTrigger.appPaused);
      expect(rig.store.log, ['save a 3000', 'pause a', 'flush', 'flushed']);
      expect(rig.saver.isPlaying, isTrue);
      await rig.advance(_s(2));
      expect(rig.store.saves.last, 'save a 5000');
      // Unchanged, a lifecycle save still refreshes the marker and flushes.
      rig.store.log.clear();
      await rig.saver.save(_a, 1, SaveTrigger.appDetached);
      expect(rig.store.log, ['pause a', 'flush', 'flushed']);
    });
  });

  group('engine crash safety', () {
    /// An engine on fakes over [store] for book [_a] (one hour).
    PlaybackEngine engineOn(FakeClock clock, PlaybackStore store) {
      final source = FakeBookSource()
        ..add(
          const PlayableBook(
            id: _a,
            title: 'A',
            files: [
              PlayableFile(
                index: 0,
                location: '/a/1.mp3',
                duration: Duration(hours: 1),
              ),
            ],
          ),
        );
      return PlaybackEngine(
        backend: FakeAudioBackend(
          clock,
          durations: const {'/a/1.mp3': Duration(hours: 1)},
        ),
        store: store,
        source: source,
        clock: clock,
      );
    }

    /// Lets [d] pass in 100 ms steps, letting writes land as in real time
    /// (the fake store stamps pause times when a write runs).
    Future<void> run(FakeClock clock, Duration d) async {
      var left = d;
      while (left > Duration.zero) {
        final step = left < const Duration(milliseconds: 100)
            ? left
            : const Duration(milliseconds: 100);
        clock.advance(step);
        left -= step;
        await pumpEventQueue();
      }
    }

    FakePlaybackStore newStore(FakeClock clock) =>
        FakePlaybackStore(clock, {_a: _hourMs}, deferPositions: true);

    for (final speed in [1.0, 2.0, 0.5]) {
      test(
        'a kill at any moment loses at most 5 s of audio at ${speed}x',
        () async {
          // Kill points from just after a save to just before the next one.
          for (final killAtMs in [5100, 7300, 9999, 12345, 14999, 23456]) {
            final clock = FakeClock();
            final store = newStore(clock);
            final engine = engineOn(clock, store);
            await engine.load(_a);
            await engine.setSpeed(speed);
            await engine.play();
            await run(clock, Duration(milliseconds: killAtMs));
            await pumpEventQueue();
            // The true audio position (the state may lag one backend tick).
            final kill = Duration(
              microseconds: (killAtMs * 1000 * speed).round(),
            );
            // Crash: no pause, no dispose; timers die, pending writes vanish.
            clock.cancelAllTimers();
            final after = store.afterCrash();
            final next = engineOn(clock, after);
            await next.load(_a);
            final resumed = next.state.position;
            expect(resumed, lessThanOrEqualTo(kill));
            expect(
              kill - resumed,
              lessThanOrEqualTo(const Duration(seconds: 5)),
              reason: 'kill at $killAtMs ms, ${speed}x',
            );
            await next.dispose();
          }
        },
      );
    }

    test('a crash right after starting does not use a stale pause', () async {
      final clock = FakeClock();
      final store = newStore(clock);
      // Paused yesterday at 10:00.
      var engine = engineOn(clock, store);
      await engine.load(_a);
      await engine.seek(const Duration(minutes: 10));
      await engine.play();
      await engine.pause();
      await engine.dispose();
      clock.advance(const Duration(days: 1));
      // Today: resume (rewinds 30 s for the day-long pause), listen 3 s,
      // crash before any periodic save.
      engine = engineOn(clock, store);
      await engine.load(_a);
      await engine.play();
      expect(engine.state.position, const Duration(minutes: 9, seconds: 30));
      await run(clock, const Duration(seconds: 3));
      clock.cancelAllTimers();
      final after = store.afterCrash();
      // Restart 2 s later: the pause is measured from the start of today's
      // listening (5 s), not from yesterday, so no second rewind.
      clock.advance(const Duration(seconds: 2));
      final next = engineOn(clock, after);
      await next.load(_a);
      await next.play();
      expect(next.state.position, const Duration(minutes: 9, seconds: 30));
      await next.dispose();
    });

    test(
      'smart rewind after a crash counts the time since the last save',
      () async {
        final cases = <(Duration, Duration)>[
          // (restart delay after the kill, expected rewind)
          (Duration.zero, Duration.zero), // 4.9 s since the save
          (const Duration(seconds: 4), Duration.zero), // 8.9 s
          (const Duration(seconds: 6), const Duration(seconds: 5)), // 10.9 s
          (const Duration(minutes: 30), const Duration(seconds: 15)),
          (const Duration(hours: 3), const Duration(seconds: 30)),
        ];
        for (final (delay, rewind) in cases) {
          final clock = FakeClock();
          final store = newStore(clock);
          final engine = engineOn(clock, store);
          await engine.load(_a);
          await engine.seek(const Duration(minutes: 20));
          await engine.play();
          // Saves at 20:05 and 20:10; killed at 20:14.9.
          await run(clock, const Duration(milliseconds: 14900));
          await pumpEventQueue();
          clock.cancelAllTimers();
          final after = store.afterCrash();
          clock.advance(delay);
          final next = engineOn(clock, after);
          await next.load(_a);
          const saved = Duration(minutes: 20, seconds: 10);
          expect(next.state.position, saved);
          await next.play();
          expect(next.state.position, saved - rewind, reason: '$delay');
          await next.dispose();
        }
      },
    );

    test('pause completes only when the position is durable', () async {
      final clock = FakeClock();
      final store = newStore(clock);
      final engine = engineOn(clock, store);
      await engine.load(_a);
      await engine.play();
      clock.advance(const Duration(seconds: 3));
      await pumpEventQueue();
      final gate = Completer<void>();
      store.flushGate = () => gate.future;
      var paused = false;
      final pause = engine.pause().then((_) => paused = true);
      await pumpEventQueue();
      expect(engine.state.status, PlaybackStatus.paused);
      expect(paused, isFalse);
      // Other commands are not blocked by the slow flush.
      await engine.seek(const Duration(seconds: 1));
      expect(engine.state.position, const Duration(seconds: 1));
      store.flushGate = null;
      gate.complete();
      await pause;
      expect(paused, isTrue);
      await pumpEventQueue();
      expect(store.durablePositions[_a], 1000);
      await engine.dispose();
    });

    test('onAppPaused while playing saves durably and keeps playing', () async {
      final clock = FakeClock();
      final store = newStore(clock);
      final engine = engineOn(clock, store);
      await engine.load(_a);
      await engine.play();
      clock.advance(const Duration(milliseconds: 3700));
      await pumpEventQueue();
      await engine.onAppPaused();
      expect(store.durablePositions[_a], 3700);
      expect(engine.state.status, PlaybackStatus.playing);
      await run(clock, const Duration(seconds: 2));
      await engine.onAppDetached();
      expect(store.durablePositions[_a], 5700);
      expect(engine.state.status, PlaybackStatus.playing);
      // Without a book, and after dispose, they are harmless no-ops.
      await engine.dispose();
      await engine.onAppPaused();
      final idle = engineOn(clock, store);
      await idle.onAppPaused();
      await idle.dispose();
    });

    test('file-backed: a crash keeps the position within 5 s', () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final dir = await Directory.systemTemp.createTemp('golpo_saver_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/library.sqlite');
      final clock = FakeClock(DateTime(2026, 12, 9, 12));

      var db = LibraryDatabase(NativeDatabase(file));
      final book = await DriftLibraryRepository(db).createBook(
        const NewBook(
          title: 'A',
          files: [NewBookFile(relativePath: 'a.mp3', durationMs: _hourMs)],
        ),
      );
      PlaybackEngine engineOver(LibraryDatabase db) {
        final source = FakeBookSource()
          ..add(
            PlayableBook(
              id: book.id,
              title: 'A',
              files: const [
                PlayableFile(
                  index: 0,
                  location: '/a/1.mp3',
                  duration: Duration(hours: 1),
                ),
              ],
            ),
          );
        return PlaybackEngine(
          backend: FakeAudioBackend(
            clock,
            durations: const {'/a/1.mp3': Duration(hours: 1)},
          ),
          // The real 2 s debounce, on the fake clock.
          store: ProgressPlaybackStore(
            DriftProgressStore(db, clock: clock.now, timers: clock.schedule),
          ),
          source: source,
          clock: clock,
        );
      }

      Future<void> settle() async {
        for (var i = 0; i < 5; i++) {
          await pumpEventQueue();
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
      }

      final engine = engineOver(db);
      await engine.load(book.id);
      await engine.play();
      // Tick in small steps, letting the database keep up like real time.
      for (var i = 0; i < 115; i++) {
        clock.advance(const Duration(milliseconds: 100));
        await settle();
      }
      // Killed at 11.5 s: the library store alone would still hold the 10 s
      // save in its 2 s debounce (due at 12 s) and lose 6.5 s.
      const kill = Duration(milliseconds: 11500);
      // Crash: no pause, no dispose, the debounce timer dies with the
      // process and the connection goes away.
      clock.cancelAllTimers();
      await db.close();

      db = LibraryDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final next = engineOver(db);
      await next.load(book.id);
      final resumed = next.state.position;
      expect(resumed, lessThanOrEqualTo(kill));
      expect(kill - resumed, lessThanOrEqualTo(const Duration(seconds: 5)));
      expect(resumed, const Duration(seconds: 10));
      // The pause time is the last save, so an immediate resume does not
      // rewind (Drift keeps whole seconds: 1.5 s here).
      await next.play();
      expect(next.state.position, const Duration(seconds: 10));
      await next.dispose();
    });
  });
}
