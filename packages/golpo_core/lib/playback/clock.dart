/// Time and timers for the playback domain, so tests never wait.
library;

import 'dart:async';

/// The source of wall-clock time and timers.
///
/// The engine's position saver and the sleep timer depend on this instead of
/// `DateTime.now` and `Timer`. The sleep timer counts real (wall-clock) time,
/// so it measures with [now] and does not scale by playback speed.
///
/// Contract for every implementation:
///
/// - [now] never goes backwards between two calls made one after the other.
/// - A timer fires its callback at most once (one-shot) or repeatedly until
///   cancelled (repeating), never before its delay has passed on this clock.
/// - Callbacks run one at a time, in the order of their due time; timers with
///   equal due time fire in the order they were created.
/// - A cancelled timer never fires again, even when its callback was already
///   due; `cancel` may be called any number of times.
/// - A callback may create and cancel timers, including its own.
abstract interface class Clock {
  /// The current wall-clock time.
  DateTime now();

  /// Runs [callback] once after [delay] (a zero or negative delay fires as
  /// soon as the clock next runs timers).
  Timer schedule(Duration delay, void Function() callback);

  /// Runs [callback] every [period] until the returned timer is cancelled.
  /// [period] must be greater than zero, otherwise an [ArgumentError] is
  /// thrown.
  Timer scheduleRepeating(Duration period, void Function() callback);
}

/// The real clock: `DateTime.now` and `dart:async` timers.
final class SystemClock implements Clock {
  /// Creates the system clock.
  const SystemClock();

  @override
  DateTime now() => DateTime.now();

  @override
  Timer schedule(Duration delay, void Function() callback) =>
      Timer(delay, callback);

  @override
  Timer scheduleRepeating(Duration period, void Function() callback) {
    if (period <= Duration.zero) {
      throw ArgumentError.value(period, 'period', 'must be greater than zero');
    }
    return Timer.periodic(period, (_) => callback());
  }
}
