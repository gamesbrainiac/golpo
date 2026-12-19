@Tags(['sleep-timer'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../steps/playback_world.dart';
import '../steps/registry.dart';

void main() {
  late PlaybackWorld world;
  late SleepTimer timer;
  late ManualShakeSource shakes;

  const second = Duration(seconds: 1);

  setUp(() async {
    world = PlaybackWorld.of(ScenarioContext())
      ..defineBook(const [Duration(hours: 10)]);
    shakes = ManualShakeSource();
    timer = SleepTimer(
      engine: world.engine,
      clock: world.clock,
      shakes: shakes,
    );
    addTearDown(timer.dispose);
    addTearDown(shakes.dispose);
    await world.play();
  });

  Future<void> shake() async {
    shakes.shake();
    await world.advance(Duration.zero);
  }

  group('extend in the last minute', () {
    test('a shake adds the last chosen duration', () async {
      timer.startPreset(15);
      await world.advance(const Duration(minutes: 14, seconds: 20));
      expect(timer.remaining, const Duration(seconds: 40));
      await shake();
      expect(timer.remaining, const Duration(minutes: 15, seconds: 40));
      expect(timer.state.isRunning, isTrue);
      expect(timer.state.total, const Duration(minutes: 30));
      await world.advance(const Duration(minutes: 15));
      expect(world.state.status, PlaybackStatus.playing);
      await world.advance(const Duration(seconds: 41));
      expect(world.state.status, PlaybackStatus.paused);
    });

    test('before the last minute nothing happens', () async {
      timer.startPreset(15);
      await world.advance(const Duration(minutes: 13, seconds: 59));
      expect(timer.remaining, const Duration(minutes: 1, seconds: 1));
      await shake();
      expect(timer.remaining, const Duration(minutes: 1, seconds: 1));
      await world.advance(const Duration(minutes: 1, seconds: 1));
      expect(world.state.status, PlaybackStatus.paused);
    });

    test('during the fade it restores the gain at once and goes on', () async {
      timer.startPreset(5);
      await world.advance(const Duration(minutes: 4, seconds: 45));
      expect(world.backend.volume, lessThan(0.6));
      expect(await timer.extend(), isTrue);
      await world.advance(Duration.zero);
      expect(world.backend.volume, 1.0);
      expect(timer.remaining, const Duration(minutes: 5, seconds: 15));
      // The fade runs again over the last 30 seconds of the longer timer.
      await world.advance(const Duration(minutes: 4, seconds: 45));
      expect(world.backend.volume, 1.0);
      await world.advance(const Duration(seconds: 15));
      expect(world.backend.volume, closeTo(0.5, 0.04));
      await world.advance(const Duration(seconds: 15));
      expect(world.state.status, PlaybackStatus.paused);
      expect(world.backend.volume, 1.0);
    });

    test('repeated extends add the same amount each time', () async {
      timer.startPreset(10);
      await world.advance(const Duration(minutes: 9, seconds: 30));
      await shake();
      expect(timer.remaining, const Duration(minutes: 10, seconds: 30));
      await world.advance(const Duration(minutes: 10));
      await shake();
      expect(timer.remaining, const Duration(minutes: 10, seconds: 30));
    });

    test('a tap extends even when shake-to-extend is off', () async {
      timer.shakeToExtend = false;
      timer.startPreset(5);
      await world.advance(const Duration(minutes: 4, seconds: 30));
      await shake();
      expect(timer.remaining, const Duration(seconds: 30));
      expect(await timer.extend(), isTrue);
      expect(timer.remaining, const Duration(minutes: 5, seconds: 30));
    });

    test('with no timer extend does nothing', () async {
      expect(await timer.extend(), isFalse);
      await shake();
      expect(timer.state.status, SleepTimerStatus.idle);
    });

    test('a paused timer in its last minute can be extended', () async {
      timer.startPreset(5);
      await world.advance(const Duration(minutes: 4, seconds: 30));
      await world.pause();
      expect(await timer.extend(), isTrue);
      expect(timer.remaining, const Duration(minutes: 5, seconds: 30));
      expect(timer.state.counting, isFalse);
      await world.play();
      expect(timer.state.counting, isTrue);
    });
  });

  group('end of chapter', () {
    test('extends by 10 minutes as a duration timer', () async {
      world = PlaybackWorld.of(ScenarioContext())
        ..defineBook(
          const [Duration(minutes: 60)],
          chapters: const [
            PlayableChapter(
              index: 0,
              title: 'One',
              start: Duration.zero,
              end: Duration(minutes: 10),
            ),
            PlayableChapter(
              index: 1,
              title: 'Two',
              start: Duration(minutes: 10),
              end: Duration(minutes: 60),
            ),
          ],
        );
      final t = SleepTimer(engine: world.engine, clock: world.clock);
      addTearDown(t.dispose);
      await world.seek(const Duration(minutes: 9, seconds: 30));
      await world.play();
      t.startEndOfChapter();
      expect(await t.extend(), isTrue);
      expect(t.state.mode, SleepTimerMode.duration);
      expect(t.state.targetEnd, isNull);
      expect(t.remaining, const Duration(minutes: 10, seconds: 30));
      await world.advance(const Duration(minutes: 10, seconds: 31));
      expect(world.state.status, PlaybackStatus.paused);
      expect(world.state.position, greaterThan(const Duration(minutes: 10)));
    });
  });

  group('resume window after expiry', () {
    Future<void> expire({Duration after = Duration.zero}) async {
      timer.startPreset(5);
      await world.advance(const Duration(minutes: 5));
      expect(timer.state.status, SleepTimerStatus.expired);
      expect(world.state.status, PlaybackStatus.paused);
      await world.advance(after);
    }

    test('a shake within 30 seconds resumes and starts a new timer', () async {
      await expire(after: const Duration(seconds: 10));
      await shake();
      expect(world.state.status, PlaybackStatus.playing);
      expect(timer.state.status, SleepTimerStatus.running);
      expect(timer.state.total, const Duration(minutes: 5));
      expect(timer.remaining, const Duration(minutes: 5));
      expect(world.backend.volume, 1.0);
    });

    test('the window is exactly 30 seconds', () async {
      await expire(after: const Duration(seconds: 30));
      await shake();
      expect(world.state.status, PlaybackStatus.playing);
    });

    test('after the window a shake does nothing', () async {
      await expire(after: const Duration(seconds: 31));
      await shake();
      expect(world.state.status, PlaybackStatus.paused);
      expect(timer.state.status, SleepTimerStatus.expired);
      expect(await timer.extend(), isFalse);
    });

    test('a tap resumes too, with shake-to-extend off', () async {
      timer.shakeToExtend = false;
      await expire(after: const Duration(seconds: 5));
      await shake();
      expect(world.state.status, PlaybackStatus.paused);
      expect(await timer.extend(), isTrue);
      expect(world.state.status, PlaybackStatus.playing);
      expect(timer.state.isRunning, isTrue);
    });

    test('a source that delivers nothing leaves it paused', () async {
      await expire(after: const Duration(seconds: 5));
      await world.advance(const Duration(minutes: 1));
      expect(world.state.status, PlaybackStatus.paused);
    });

    test('cancel closes the window', () async {
      await expire();
      timer.cancel();
      expect(await timer.extend(), isFalse);
    });

    test('the resumed timer can be shaken again in its last minute', () async {
      await expire();
      await shake();
      await world.advance(const Duration(minutes: 4, seconds: 30));
      await shake();
      expect(timer.remaining, const Duration(minutes: 5, seconds: 30));
    });
  });

  group('state and JSON', () {
    test('the resume window survives a round trip', () async {
      timer.startPreset(10);
      await world.advance(const Duration(minutes: 10));
      final state = timer.state;
      expect(state.status, SleepTimerStatus.expired);
      expect(state.lastChosen, const Duration(minutes: 10));
      expect(state.resumeUntil, isNotNull);
      final back = SleepTimerState.fromJson(state.toJson());
      expect(back, state);
      expect(back.resumeUntil, state.resumeUntil);
    });

    test('older JSON without the new keys still loads', () {
      final back = SleepTimerState.fromJson({
        'status': 'idle',
        'mode': 'duration',
        'totalMicros': 0,
        'remainingMicros': 0,
      });
      expect(back.lastChosen, isNull);
      expect(back.resumeUntil, isNull);
    });
  });

  test('a shake event is ignored once disposed', () async {
    timer.startPreset(5);
    await timer.dispose();
    shakes.shake();
    await world.advance(second);
  });
}
