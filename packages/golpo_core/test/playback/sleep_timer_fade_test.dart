@Tags(['sleep-timer'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../steps/playback_world.dart';
import '../steps/registry.dart';

void main() {
  late PlaybackWorld world;
  late SleepTimer timer;

  const second = Duration(seconds: 1);

  setUp(() async {
    world = PlaybackWorld.of(ScenarioContext())
      ..defineBook(const [Duration(hours: 10)]);
    timer = SleepTimer(engine: world.engine, clock: world.clock);
    addTearDown(timer.dispose);
    await world.play();
  });

  test('the gain stays at full until the last 30 seconds', () async {
    timer.startPreset(5);
    await world.advance(const Duration(minutes: 4, seconds: 30));
    expect(world.backend.callsNamed('setVolume'), isEmpty);
    await world.advance(second);
    expect(world.backend.volume, closeTo(29 / 30, 1e-9));
  });

  test('the gain falls linearly in 1 second steps, then restores', () async {
    timer.startPreset(5);
    await world.advance(const Duration(minutes: 4, seconds: 30));
    var last = world.backend.volume;
    for (var s = 1; s <= 29; s++) {
      await world.advance(second);
      expect(world.backend.volume, closeTo((30 - s) / 30, 1e-9));
      expect(world.backend.volume, lessThan(last));
      last = world.backend.volume;
    }
    await world.advance(second);
    expect(world.state.status, PlaybackStatus.paused);
    expect(world.engine.fadeGain, 1.0);
    expect(world.backend.volume, 1.0);
    final volumes = [
      for (final c in world.backend.callsNamed('setVolume')) c.args.single,
    ];
    expect(volumes, contains(0.0));
  });

  test('gain is untouched well before the fade window', () async {
    timer.startPreset(5);
    await world.advance(const Duration(minutes: 1));
    expect(world.backend.callsNamed('setVolume'), isEmpty);
  });

  test('cancel during the fade restores the gain at once', () async {
    timer.startPreset(5);
    await world.advance(const Duration(minutes: 4, seconds: 45));
    expect(world.backend.volume, lessThan(0.6));
    timer.cancel();
    await world.advance(Duration.zero);
    expect(world.backend.volume, 1.0);
    await world.advance(const Duration(minutes: 1));
    expect(world.state.status, PlaybackStatus.playing);
    expect(world.backend.volume, 1.0);
  });

  test('starting a new timer during the fade restores the gain', () async {
    timer.startPreset(5);
    await world.advance(const Duration(minutes: 4, seconds: 45));
    timer.startPreset(10);
    await world.advance(Duration.zero);
    expect(world.backend.volume, 1.0);
  });

  test('pausing holds the fade and resuming continues it', () async {
    timer.startPreset(5);
    await world.advance(const Duration(minutes: 4, seconds: 40));
    final held = world.backend.volume;
    await world.pause();
    await world.advance(const Duration(minutes: 3));
    expect(world.backend.volume, held);
    expect(timer.remaining, const Duration(seconds: 20));
    await world.play();
    await world.advance(second);
    expect(world.backend.volume, closeTo(19 / 30, 1e-9));
  });

  test('turning fade off mid-fade restores the gain', () async {
    timer.startPreset(5);
    await world.advance(const Duration(minutes: 4, seconds: 40));
    timer.fadeOut = false;
    await world.advance(second);
    expect(world.backend.volume, 1.0);
  });

  test('with fade off the timer pauses directly, gain untouched', () async {
    timer.fadeOut = false;
    timer.startPreset(5);
    await world.advance(const Duration(minutes: 5));
    expect(world.state.status, PlaybackStatus.paused);
    expect(world.backend.callsNamed('setVolume'), isEmpty);
  });

  test(
    'the fade works with the player gain only (boost and duck combine)',
    () async {
      await world.engine.setDucked(ducked: true);
      expect(world.backend.volume, EngineDuck.level);
      timer.startPreset(5);
      await world.advance(const Duration(minutes: 4, seconds: 45));
      expect(world.backend.volume, lessThan(EngineDuck.level));
      timer.cancel();
      await world.advance(Duration.zero);
      expect(world.backend.volume, EngineDuck.level);
    },
  );
}

/// The ducked level.
abstract final class EngineDuck {
  static const double level = PlaybackEngine.duckVolume;
}
