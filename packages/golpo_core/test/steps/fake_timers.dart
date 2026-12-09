/// A manually advanced replacement for [Timer], so tests never sleep.
library;

import 'dart:async';

/// Hands out [FakeTimer]s and fires them when [elapse] passes their delay.
class FakeTimers {
  final List<FakeTimer> _timers = [];
  Duration _now = Duration.zero;

  /// Pass as the `timers` argument of a store.
  Timer create(Duration delay, void Function() action) {
    final timer = FakeTimer._(_now + delay, action);
    _timers.add(timer);
    return timer;
  }

  /// Number of timers that are scheduled and not yet fired or cancelled.
  int get active => _timers.where((t) => t.isActive).length;

  /// Advances time by [by], firing due timers in order.
  void elapse(Duration by) {
    final target = _now + by;
    while (true) {
      final due = _timers.where((t) => t.isActive && t._at <= target).toList()
        ..sort((a, b) => a._at.compareTo(b._at));
      if (due.isEmpty) break;
      final next = due.first;
      _now = next._at;
      next._fire();
    }
    _now = target;
  }
}

/// A timer created by [FakeTimers].
class FakeTimer implements Timer {
  FakeTimer._(this._at, this._action);

  final Duration _at;
  final void Function() _action;
  bool _active = true;
  int _ticks = 0;

  void _fire() {
    _active = false;
    _ticks++;
    _action();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => _ticks;
}
