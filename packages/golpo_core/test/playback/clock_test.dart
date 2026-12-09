import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import 'clock_contract.dart';

void main() {
  late FakeClock fake;
  clockContract(
    'FakeClock',
    () => fake = FakeClock(),
    elapse: (d) async => fake.advance(d),
  );
  clockContract(
    'SystemClock',
    () => const SystemClock(),
    elapse: Future<void>.delayed,
  );

  group('FakeClock', () {
    test('advance moves now and fires due timers in order', () {
      final clock = FakeClock(DateTime.utc(2026, 5, 1));
      final log = <String>[];
      clock.schedule(const Duration(seconds: 5), () => log.add('b'));
      clock.schedule(const Duration(seconds: 2), () => log.add('a'));
      clock.schedule(const Duration(seconds: 5), () => log.add('c'));
      clock.advance(const Duration(seconds: 4));
      expect(log, ['a']);
      expect(clock.now(), DateTime.utc(2026, 5, 1, 0, 0, 4));
      clock.advance(const Duration(seconds: 1));
      expect(log, ['a', 'b', 'c']);
    });

    test('now equals the due time inside a callback', () {
      final clock = FakeClock(DateTime.utc(2026));
      late DateTime seen;
      clock.schedule(const Duration(seconds: 3), () => seen = clock.now());
      clock.advance(const Duration(seconds: 10));
      expect(seen, DateTime.utc(2026, 1, 1, 0, 0, 3));
      expect(clock.now(), DateTime.utc(2026, 1, 1, 0, 0, 10));
    });

    test('repeating timers fire once per period and timers made in callbacks '
        'inside the window fire too', () {
      final clock = FakeClock();
      var ticks = 0;
      var nested = 0;
      clock.scheduleRepeating(const Duration(seconds: 1), () => ticks++);
      clock.schedule(const Duration(seconds: 1), () {
        clock.schedule(const Duration(seconds: 1), () => nested++);
      });
      clock.advance(const Duration(seconds: 5));
      expect(ticks, 5);
      expect(nested, 1);
    });

    test('negative advance is rejected; zero fires due zero-delay timers', () {
      final clock = FakeClock();
      expect(
        () => clock.advance(const Duration(seconds: -1)),
        throwsArgumentError,
      );
      var fired = false;
      clock.schedule(Duration.zero, () => fired = true);
      clock.advance(Duration.zero);
      expect(fired, isTrue);
      expect(clock.pendingTimers, 0);
    });
  });
}
