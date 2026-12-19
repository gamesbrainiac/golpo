@Tags(['sleep-timer'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../steps/playback_world.dart';
import '../steps/registry.dart';

void main() {
  DateTime at(int h, int m) => DateTime(2026, 3, 8, h, m);

  group('SleepTimerWindow.contains', () {
    const day = SleepTimerWindow(
      enabled: true,
      startMinute: 9 * 60,
      endMinute: 17 * 60,
    );
    const night = SleepTimerWindow(enabled: true);

    test('same-day window: inside, outside and both edges', () {
      expect(day.contains(at(12, 0)), isTrue);
      expect(day.contains(at(8, 59)), isFalse);
      expect(day.contains(at(9, 0)), isTrue);
      expect(day.contains(at(16, 59)), isTrue);
      expect(day.contains(at(17, 0)), isFalse);
    });

    test('a window spanning midnight', () {
      expect(night.contains(at(23, 15)), isTrue);
      expect(night.contains(at(0, 0)), isTrue);
      expect(night.contains(at(5, 59)), isTrue);
      expect(night.contains(at(6, 0)), isFalse);
      expect(night.contains(at(14, 0)), isFalse);
      expect(night.contains(at(21, 59)), isFalse);
      expect(night.contains(at(22, 0)), isTrue);
    });

    test('start equal to end is never; disabled is never', () {
      const same = SleepTimerWindow(
        enabled: true,
        startMinute: 600,
        endMinute: 600,
      );
      expect(same.contains(at(10, 0)), isFalse);
      expect(same.contains(at(3, 0)), isFalse);
      expect(night.copyWith(enabled: false).contains(at(23, 0)), isFalse);
    });

    test('encode and decode round-trip; garbage gives the default', () {
      final w = night.copyWith(
        startMinute: 21 * 60,
        endMinute: 5 * 60,
        duration: const Duration(minutes: 45),
      );
      expect(SleepTimerWindow.decode(w.encode()), w);
      expect(SleepTimerWindow.decode('x'), const SleepTimerWindow());
      expect(SleepTimerWindow.decode(null), const SleepTimerWindow());
      expect(SleepTimerWindow.decode('1,1500,0,30'), const SleepTimerWindow());
    });
  });

  group('auto-activation', () {
    late PlaybackWorld world;
    late SleepTimer timer;

    setUp(() async {
      world = PlaybackWorld.of(ScenarioContext())
        ..defineBook(const [Duration(hours: 10)]);
      timer = SleepTimer(
        engine: world.engine,
        clock: world.clock,
        autoWindow: const SleepTimerWindow(
          enabled: true,
          duration: Duration(minutes: 30),
        ),
      );
      addTearDown(timer.dispose);
    });

    test('a start inside the window starts the timer', () async {
      await world.advance(const Duration(hours: 23));
      await world.play();
      expect(timer.state.status, SleepTimerStatus.running);
      expect(timer.state.total, const Duration(minutes: 30));
    });

    test('a start outside the window does nothing', () async {
      await world.advance(const Duration(hours: 14));
      await world.play();
      expect(timer.state.status, SleepTimerStatus.idle);
    });

    test('a running timer is left alone', () async {
      await world.advance(const Duration(hours: 23));
      timer.startPreset(10);
      await world.play();
      expect(timer.state.total, const Duration(minutes: 10));
    });

    test('cancel holds for the session; the next start re-arms', () async {
      await world.advance(const Duration(hours: 23));
      await world.play();
      timer.cancel();
      await world.advance(const Duration(minutes: 5));
      expect(timer.state.status, SleepTimerStatus.idle);
      await world.pause();
      await world.play();
      expect(timer.state.status, SleepTimerStatus.running);
    });

    test('off or no window starts nothing', () async {
      timer.autoWindow = timer.autoWindow!.copyWith(enabled: false);
      await world.advance(const Duration(hours: 23));
      await world.play();
      expect(timer.state.status, SleepTimerStatus.idle);
    });

    test('a shake resume after expiry still works', () async {
      await world.advance(const Duration(hours: 23));
      await world.play();
      await world.advance(const Duration(minutes: 30, seconds: 5));
      expect(timer.state.status, SleepTimerStatus.expired);
      expect(await timer.extend(), isTrue);
      expect(timer.state.status, SleepTimerStatus.running);
      expect(timer.state.total, const Duration(minutes: 30));
    });
  });
}
