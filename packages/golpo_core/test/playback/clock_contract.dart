/// Behaviour every [Clock] must show.
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

/// Registers the contract tests. [elapse] lets the given time pass on the
/// clock under test (advance the fake; wait for the system clock). Delays
/// used are at least 20 ms apart so real timers keep their order.
void clockContract(
  String name,
  Clock Function() create, {
  required Future<void> Function(Duration) elapse,
}) {
  group('Clock contract: $name', () {
    late Clock clock;
    setUp(() => clock = create());

    test('now does not go backwards', () async {
      final a = clock.now();
      await elapse(const Duration(milliseconds: 30));
      expect(clock.now().isBefore(a), isFalse);
    });

    test('a one-shot timer fires once, after its delay', () async {
      var fired = 0;
      clock.schedule(const Duration(milliseconds: 40), () => fired++);
      await elapse(const Duration(milliseconds: 10));
      expect(fired, 0);
      await elapse(const Duration(milliseconds: 100));
      expect(fired, 1);
      await elapse(const Duration(milliseconds: 100));
      expect(fired, 1);
    });

    test('timers fire in due order', () async {
      final order = <int>[];
      clock.schedule(const Duration(milliseconds: 80), () => order.add(2));
      clock.schedule(const Duration(milliseconds: 20), () => order.add(1));
      await elapse(const Duration(milliseconds: 200));
      expect(order, [1, 2]);
    });

    test('a repeating timer fires until cancelled', () async {
      var fired = 0;
      late Timer timer;
      timer = clock.scheduleRepeating(const Duration(milliseconds: 30), () {
        fired++;
      });
      await elapse(const Duration(milliseconds: 200));
      expect(fired, greaterThanOrEqualTo(2));
      timer.cancel();
      timer.cancel();
      expect(timer.isActive, isFalse);
      final after = fired;
      await elapse(const Duration(milliseconds: 200));
      expect(fired, after);
    });

    test('a cancelled one-shot never fires', () async {
      var fired = false;
      clock
          .schedule(const Duration(milliseconds: 30), () => fired = true)
          .cancel();
      await elapse(const Duration(milliseconds: 100));
      expect(fired, isFalse);
    });

    test('a callback may cancel another timer', () async {
      var fired = false;
      final victim = clock.schedule(
        const Duration(milliseconds: 80),
        () => fired = true,
      );
      clock.schedule(const Duration(milliseconds: 20), victim.cancel);
      await elapse(const Duration(milliseconds: 200));
      expect(fired, isFalse);
    });

    test('a zero repeating period is rejected', () {
      expect(
        () => clock.scheduleRepeating(Duration.zero, () {}),
        throwsArgumentError,
      );
    });
  });
}
