@Tags(['sleep-timer'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../steps/playback_world.dart';
import '../steps/registry.dart';

PlayableChapter _chapter(int i, int startMin, int endMin) => PlayableChapter(
  index: i,
  title: 'Chapter ${i + 1}',
  start: Duration(minutes: startMin),
  end: Duration(minutes: endMin),
);

void main() {
  late PlaybackWorld world;
  late SleepTimer timer;

  const second = Duration(seconds: 1);

  // The fake clock jumps to the end of a step before its timers run, so
  // anything that must react in between (the pause) is advanced in seconds.
  Future<void> run(Duration d) async {
    for (var i = 0; i < d.inSeconds; i++) {
      await world.advance(second);
    }
  }

  setUp(() async {
    world = PlaybackWorld.of(ScenarioContext())
      ..defineBook(
        const [Duration(minutes: 30)],
        chapters: [
          _chapter(0, 0, 10),
          _chapter(1, 10, 20),
          _chapter(2, 20, 30),
        ],
      );
    timer = SleepTimer(engine: world.engine, clock: world.clock);
    addTearDown(timer.dispose);
    await world.seek(const Duration(minutes: 6));
    await world.play();
  });

  test('remaining is the book time left divided by the speed', () async {
    timer.startEndOfChapter();
    expect(timer.state.mode, SleepTimerMode.endOfChapter);
    expect(timer.remaining, const Duration(minutes: 4));
    expect(timer.state.targetEnd, const Duration(minutes: 10));
    await world.engine.setSpeed(2);
    await world.advance(Duration.zero);
    expect(timer.remaining, const Duration(minutes: 2));
  });

  test('remaining follows the speed the output really plays at', () async {
    var heard = 3.0;
    final slow = SleepTimer(
      engine: world.engine,
      clock: world.clock,
      playedSpeed: (chosen) => heard,
    );
    addTearDown(slow.dispose);
    await world.engine.setSpeed(3);
    heard = 2;
    slow.startEndOfChapter();
    expect(slow.remaining, const Duration(minutes: 2));
  });

  test('pauses at the chapter end, not into the next chapter', () async {
    timer.startEndOfChapter();
    await run(const Duration(minutes: 4, seconds: 5));
    expect(timer.state.status, SleepTimerStatus.expired);
    expect(world.state.status, PlaybackStatus.paused);
    expect(
      world.state.position,
      lessThanOrEqualTo(const Duration(minutes: 10)),
    );
    expect(
      world.state.position,
      greaterThan(const Duration(minutes: 9, seconds: 58)),
    );
  });

  test('a speed change mid-way still stops at the chapter end', () async {
    timer.startEndOfChapter();
    await run(const Duration(minutes: 1));
    await world.engine.setSpeed(2);
    await run(const Duration(minutes: 1));
    expect(timer.remaining, const Duration(seconds: 30));
    await run(const Duration(seconds: 31));
    expect(timer.state.status, SleepTimerStatus.expired);
    expect(world.state.status, PlaybackStatus.paused);
    expect(
      world.state.position,
      lessThanOrEqualTo(const Duration(minutes: 10)),
    );
  });

  test('pausing freezes the countdown; target stays', () async {
    timer.startEndOfChapter();
    await world.advance(const Duration(minutes: 1));
    await world.pause();
    final left = timer.remaining;
    await world.advance(const Duration(minutes: 5));
    expect(timer.remaining, left);
    expect(timer.state.counting, isFalse);
    expect(timer.state.targetEnd, const Duration(minutes: 10));
    await world.play();
    // Smart rewind may move the position back on resume; the target stays.
    expect(timer.remaining, const Duration(minutes: 10) - world.state.position);
    await run(timer.remaining + second);
    expect(timer.state.status, SleepTimerStatus.expired);
  });

  test('a seek inside the chapter updates remaining', () async {
    timer.startEndOfChapter();
    await world.seek(const Duration(minutes: 8));
    expect(timer.remaining, const Duration(minutes: 2));
    expect(timer.state.targetEnd, const Duration(minutes: 10));
  });

  test('a seek into another chapter retargets that chapter end', () async {
    timer.startEndOfChapter();
    await world.seek(const Duration(minutes: 17));
    expect(timer.state.status, SleepTimerStatus.running);
    expect(timer.state.targetEnd, const Duration(minutes: 20));
    expect(timer.remaining, const Duration(minutes: 3));
    await world.seek(const Duration(minutes: 2));
    expect(timer.state.targetEnd, const Duration(minutes: 10));
  });

  test('the next chapter button retargets', () async {
    timer.startEndOfChapter();
    await world.engine.nextChapter();
    await world.advance(Duration.zero);
    expect(timer.state.status, SleepTimerStatus.running);
    expect(timer.state.targetEnd, const Duration(minutes: 20));
    expect(timer.remaining, const Duration(minutes: 10));
  });

  test('the last chapter ends at the end of the book', () async {
    await world.seek(const Duration(minutes: 29));
    timer.startEndOfChapter();
    expect(timer.state.targetEnd, const Duration(minutes: 30));
    await run(const Duration(minutes: 1, seconds: 2));
    expect(timer.state.status, SleepTimerStatus.expired);
    expect(world.state.status, isNot(PlaybackStatus.playing));
  });

  test('fades over the last 30 real seconds before the boundary', () async {
    timer.startEndOfChapter();
    await run(const Duration(minutes: 3, seconds: 29));
    expect(world.backend.callsNamed('setVolume'), isEmpty);
    await run(const Duration(seconds: 2));
    expect(world.backend.volume, lessThan(1.0));
    await run(const Duration(seconds: 30));
    expect(world.state.status, PlaybackStatus.paused);
    expect(world.backend.volume, 1.0);
  });

  test('cancel leaves playback running', () async {
    timer.startEndOfChapter();
    timer.cancel();
    await world.advance(const Duration(minutes: 5));
    expect(world.state.status, PlaybackStatus.playing);
  });

  test('without a book there is a typed error', () {
    final bare = PlaybackWorld.of(ScenarioContext())..ensureBook();
    final t = SleepTimer(engine: bare.engine, clock: bare.clock);
    addTearDown(t.dispose);
    expect(
      t.startEndOfChapter,
      throwsA(
        isA<SleepTimerException>().having(
          (e) => e.kind,
          'kind',
          SleepTimerErrorKind.noChapter,
        ),
      ),
    );
    expect(t.state.status, SleepTimerStatus.idle);
  });

  test('a book without chapter data uses its fallback chapter', () async {
    final plain = PlaybackWorld.of(ScenarioContext())
      ..defineBook(const [Duration(minutes: 5)]);
    await plain.play();
    final t = SleepTimer(engine: plain.engine, clock: plain.clock);
    addTearDown(t.dispose);
    t.startEndOfChapter();
    expect(t.state.targetEnd, const Duration(minutes: 5));
    expect(t.remaining, const Duration(minutes: 5));
  });

  test('state round-trips through json with the mode and target', () {
    timer.startEndOfChapter();
    final back = SleepTimerState.fromJson(timer.state.toJson());
    expect(back.mode, SleepTimerMode.endOfChapter);
    expect(back.targetEnd, const Duration(minutes: 10));
    expect(back.remaining, const Duration(minutes: 4));
    expect(back.status, SleepTimerStatus.running);
  });

  test('preset timers keep their mode and no target', () {
    timer.startPreset(5);
    expect(timer.state.mode, SleepTimerMode.duration);
    expect(timer.state.targetEnd, isNull);
    expect(timer.state.toJson().containsKey('targetEndMicros'), isFalse);
  });
}
