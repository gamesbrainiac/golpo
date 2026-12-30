// The player records the audio that was really played with the positions it
// saves (add-book-summaries task 3.2, design D15).
@Timeout(Duration(seconds: 30))
@Tags(['playback-engine'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/played_tracker.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

const _a = 'a';
const _b = 'b';
Duration _s(num s) => Duration(milliseconds: (s * 1000).round());
Duration _m(int m) => Duration(minutes: m);

/// An engine over two books of two files of 30 minutes, with a chapter every
/// 10 minutes. Positions are durable only when flushed.
final class _Rig {
  _Rig({FakePlaybackStore? store}) {
    this.store =
        store ??
        FakePlaybackStore(clock, {
          for (final id in [_a, _b]) id: _m(60).inMilliseconds,
        }, deferPositions: true);
    final source = FakeBookSource();
    for (final id in [_a, _b]) {
      source.add(
        PlayableBook(
          id: id,
          title: id,
          files: [
            for (var i = 0; i < 2; i++)
              PlayableFile(index: i, location: '/$id/$i.mp3', duration: _m(30)),
          ],
          chapters: [
            for (var i = 0; i < 6; i++)
              PlayableChapter(
                index: i,
                title: '$i',
                start: _m(i * 10),
                end: _m(i * 10 + 10),
              ),
          ],
        ),
      );
    }
    backend = FakeAudioBackend(
      clock,
      durations: {
        for (final id in [_a, _b])
          for (var i = 0; i < 2; i++) '/$id/$i.mp3': _m(30),
      },
    );
    engine = PlaybackEngine(
      backend: backend,
      store: this.store,
      source: source,
      clock: clock,
    );
  }

  final clock = FakeClock();
  late final FakePlaybackStore store;
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;

  Future<void> open(String id) async {
    await engine.load(id);
    await engine.play();
    await pumpEventQueue();
  }

  /// Lets the book play for [d] of wall time.
  Future<void> listen(Duration d) async {
    clock.advance(d);
    await pumpEventQueue();
  }

  /// The stretches of [id] in whole seconds.
  List<(int, int)> played(String id) => [
    for (final s in store.playedOf(id))
      ((s.startMs / 1000).round(), (s.endMs / 1000).round()),
  ];
}

void main() {
  test('listening on is one stretch, across files', () async {
    final rig = _Rig();
    await rig.open(_a);
    await rig.listen(_m(35));
    await rig.engine.pause();
    expect(rig.played(_a), [(0, 35 * 60)]);
  });

  test('media time counts, whatever the speed', () async {
    final rig = _Rig();
    await rig.open(_a);
    await rig.engine.setSpeed(2);
    await rig.listen(_s(100));
    await rig.engine.setSpeed(0.5);
    await rig.listen(_s(100));
    await rig.engine.pause();
    expect(rig.played(_a), [(0, 250)]);
  });

  final jumps = <String, Future<void> Function(PlaybackEngine)>{
    'a seek': (e) => e.seek(_m(20)),
    'a chapter jump': (e) => e.seekToChapter(2),
    'two seeks at once': (e) async {
      final first = e.seek(_m(50));
      await e.seek(_m(20));
      await first;
    },
  };
  for (final MapEntry(key: name, value: jump) in jumps.entries) {
    test('$name leaves out what it passes over', () async {
      final rig = _Rig();
      await rig.open(_a);
      await rig.listen(_s(60));
      await jump(rig.engine);
      await rig.listen(_s(30));
      await rig.engine.pause();
      expect(rig.played(_a), [(0, 60), (1200, 1230)]);
    });
  }

  test('skipping on in small steps is not listening', () async {
    final rig = _Rig();
    await rig.open(_a);
    for (var i = 0; i < 20; i++) {
      await rig.listen(_s(0.5));
      await rig.engine.skipForward();
    }
    await rig.engine.pause();
    final total = rig.store.playedOf(_a).fold(0, (sum, s) => sum + s.lengthMs);
    expect(total, lessThanOrEqualTo(10000));
    expect(heardRuns(rig.store.playedOf(_a)), isEmpty);
  });

  test('going back plays nothing twice and loses nothing', () async {
    final rig = _Rig();
    await rig.open(_a);
    await rig.listen(_s(100));
    await rig.engine.seek(_s(40));
    await rig.listen(_s(20));
    await rig.engine.pause();
    expect(rig.played(_a), [(0, 100)]);
  });

  test('a jump while paused is not heard', () async {
    final rig = _Rig();
    await rig.open(_a);
    await rig.listen(_s(30));
    await rig.engine.pause();
    await rig.engine.seek(_m(40));
    await rig.engine.play();
    await rig.listen(_s(30));
    await rig.engine.pause();
    expect(rig.played(_a), [(0, 30), (2400, 2430)]);
  });

  test('another book and an unload end the stretch of the first', () async {
    final rig = _Rig();
    await rig.open(_a);
    await rig.listen(_s(30));
    await rig.open(_b);
    await rig.listen(_s(20));
    await rig.engine.unload(_b);
    expect(rig.played(_a), [(0, 30)]);
    expect(rig.played(_b), [(0, 20)]);
  });

  test('the end of the book is reached', () async {
    final rig = _Rig();
    await rig.engine.load(_a);
    await rig.engine.seek(_m(59));
    await rig.engine.play();
    await rig.listen(_m(2));
    expect((await rig.store.load(_a))!.finished, isTrue);
    expect(rig.played(_a), [(3540, 3600)]);
  });

  test('a crash loses at most one save, and the next start goes on', () async {
    final rig = _Rig();
    await rig.open(_a);
    await rig.listen(_s(63));
    final survived = rig.store.afterCrash();
    final end = survived.playedOf(_a).single.endMs;
    expect(end, inInclusiveRange(58000, 63000));

    final next = _Rig(store: survived);
    await next.open(_a);
    await next.listen(_s(60));
    await next.engine.pause();
    expect(next.store.playedOf(_a), hasLength(1));
    expect(next.store.playedOf(_a).single.endMs, greaterThan(end));
  });

  test('there is no write besides those of the position', () async {
    final rig = _Rig();
    await rig.open(_a);
    for (var i = 0; i < 60; i++) {
      await rig.listen(_s(1));
    }
    expect(rig.store.positionWrites, hasLength(12));
  });

  group('PlayedTracker', () {
    final start = DateTime.utc(2026);
    late PlayedTracker tracker;
    setUp(() => tracker = PlayedTracker());

    void at(num seconds, num wall, {double speed = 1}) =>
        tracker.at(_s(seconds), start.add(_s(wall)), speed: speed);

    test('a jump nobody announced is seen', () {
      at(0, 0);
      at(10, 10);
      at(500, 10.2); // another device moved the player
      at(510, 20.2);
      at(300, 20.4);
      at(305, 25.4);
      tracker.stop();
      expect(tracker.unsaved, const [
        PlayedSpan(0, 10000),
        PlayedSpan(300000, 305000),
        PlayedSpan(500000, 510000),
      ]);
    });

    test('late reports are no jump, a clock set back is', () {
      at(0, 0);
      at(60, 60); // the device slept between two reports
      at(180, 120, speed: 2);
      expect(tracker.unsaved, const [PlayedSpan(0, 180000)]);
      at(190, 50);
      at(195, 55);
      expect(tracker.unsaved, const [
        PlayedSpan(0, 180000),
        PlayedSpan(190000, 195000),
      ]);
    });

    test('ended stretches are given until they are stored', () {
      at(0, 0);
      at(10, 10);
      tracker.stop();
      at(100, 10);
      at(105, 15);
      final first = tracker.unsaved;
      expect(tracker.unsaved, first);
      tracker.saved(first);
      at(110, 20);
      // The running one is given from its start: the store joins it.
      expect(tracker.unsaved, const [PlayedSpan(100000, 110000)]);
      tracker
        ..stop()
        ..saved(first);
      expect(tracker.unsaved, const [PlayedSpan(100000, 110000)]);
      tracker.saved(tracker.unsaved);
      expect(tracker.unsaved, isEmpty);
    });

    test('no time played is nothing', () {
      at(10, 0);
      tracker.stop();
      expect(tracker.unsaved, isEmpty);
    });
  });
}
