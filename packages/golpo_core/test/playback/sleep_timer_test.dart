@Tags(['sleep-timer'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../steps/playback_world.dart';
import '../steps/registry.dart';

void main() {
  late PlaybackWorld world;
  late SleepTimer timer;

  setUp(() async {
    world = PlaybackWorld.of(ScenarioContext())
      ..defineBook(const [Duration(hours: 10)]);
    timer = SleepTimer(engine: world.engine, clock: world.clock);
    addTearDown(timer.dispose);
  });

  test('presets are exactly the spec list', () {
    expect(sleepTimerPresetMinutes, [5, 10, 15, 30, 45, 60]);
    expect(() => timer.startPreset(7), throwsArgumentError);
  });

  test('custom bounds are 1 to 720 with typed errors', () {
    expect(
      () => timer.startCustom(0),
      throwsA(
        isA<SleepTimerException>().having(
          (e) => e.kind,
          'kind',
          SleepTimerErrorKind.tooShort,
        ),
      ),
    );
    expect(
      () => timer.startCustom(721),
      throwsA(
        isA<SleepTimerException>().having(
          (e) => e.kind,
          'kind',
          SleepTimerErrorKind.tooLong,
        ),
      ),
    );
    timer.startCustom(720);
    expect(timer.remaining, const Duration(minutes: 720));
  });

  test('does not count while paused, counts while playing', () async {
    timer.startPreset(5);
    await world.advance(const Duration(minutes: 3));
    expect(timer.remaining, const Duration(minutes: 5));
    expect(timer.state.counting, isFalse);
    await world.play();
    await world.advance(const Duration(minutes: 2));
    expect(timer.remaining, const Duration(minutes: 3));
  });

  test('expiry pauses playback once and reports expired', () async {
    await world.play();
    final seen = <SleepTimerStatus>[];
    timer
      ..states.listen((s) => seen.add(s.status))
      ..startPreset(5);
    await world.advance(const Duration(minutes: 5));
    expect(timer.state.status, SleepTimerStatus.expired);
    expect(world.state.status, PlaybackStatus.paused);
    expect(seen.where((s) => s == SleepTimerStatus.expired), hasLength(1));
  });

  test('a custom expiry action replaces the pause (fade seam)', () async {
    var called = 0;
    final custom = SleepTimer(
      engine: world.engine,
      clock: world.clock,
      expiry: (engine) async => called++,
    );
    addTearDown(custom.dispose);
    await world.play();
    custom.startPreset(5);
    await world.advance(const Duration(minutes: 5));
    expect(called, 1);
    expect(world.state.status, PlaybackStatus.playing);
  });

  test('late ticks do not drift: a big clock step still expires', () async {
    await world.play();
    timer.startPreset(5);
    await world.advance(const Duration(minutes: 4, seconds: 59));
    expect(timer.remaining, const Duration(seconds: 1));
    await world.advance(const Duration(hours: 1));
    expect(timer.state.status, SleepTimerStatus.expired);
  });

  test('cancel stops the timer and leaves playback alone', () async {
    await world.play();
    timer
      ..startPreset(5)
      ..cancel();
    await world.advance(const Duration(minutes: 6));
    expect(timer.state, SleepTimerState.idle);
    expect(world.state.status, PlaybackStatus.playing);
  });

  test('state round-trips through json', () {
    timer.startPreset(10);
    final back = SleepTimerState.fromJson(timer.state.toJson());
    expect(back.total, const Duration(minutes: 10));
    expect(back.remaining, const Duration(minutes: 10));
    expect(back.status, SleepTimerStatus.running);
  });
}
