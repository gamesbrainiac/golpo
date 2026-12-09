/// A manually advanced [Clock] for tests.
library;

import 'dart:async';

import '../clock.dart';

/// A clock whose time moves only through [advance].
///
/// Honours the [Clock] contract: due timers fire in order of due time, then
/// creation order; callbacks may schedule more timers that fall inside the
/// advanced window and those fire too.
final class FakeClock implements Clock {
  /// Creates a clock reading [start] (default 2026-01-01 00:00 UTC).
  FakeClock([DateTime? start]) : _now = start ?? DateTime.utc(2026);

  DateTime _now;
  int _seq = 0;
  final List<_FakeTimer> _timers = [];

  @override
  DateTime now() => _now;

  /// Number of timers that are scheduled and not cancelled or fired.
  int get pendingTimers => _timers.where((t) => t.isActive).length;

  @override
  Timer schedule(Duration delay, void Function() callback) =>
      _add(delay, null, callback);

  @override
  Timer scheduleRepeating(Duration period, void Function() callback) {
    if (period <= Duration.zero) {
      throw ArgumentError.value(period, 'period', 'must be greater than zero');
    }
    return _add(period, period, callback);
  }

  _FakeTimer _add(Duration delay, Duration? period, void Function() cb) {
    final due = delay.isNegative ? _now : _now.add(delay);
    final timer = _FakeTimer(due, _seq++, period, cb);
    _timers.add(timer);
    return timer;
  }

  /// Cancels every timer, as the death of the process would. Timers made
  /// afterwards run normally.
  void cancelAllTimers() {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  /// Moves time forward by [by] (not negative), firing every timer that falls
  /// due, in order. A zero [by] still fires timers that are already due.
  void advance(Duration by) {
    if (by.isNegative) {
      throw ArgumentError.value(by, 'by', 'must not be negative');
    }
    final target = _now.add(by);
    while (true) {
      _timers.removeWhere((t) => !t.isActive);
      _FakeTimer? next;
      for (final t in _timers) {
        if (t.due.isAfter(target)) continue;
        if (next == null ||
            t.due.isBefore(next.due) ||
            (t.due == next.due && t.seq < next.seq)) {
          next = t;
        }
      }
      if (next == null) break;
      if (next.due.isAfter(_now)) _now = next.due;
      next.fire(this);
    }
    _now = target;
  }
}

final class _FakeTimer implements Timer {
  _FakeTimer(this.due, this.seq, this.period, this._callback);

  DateTime due;
  int seq;
  final Duration? period;
  final void Function() _callback;
  bool _active = true;
  int _ticks = 0;

  void fire(FakeClock clock) {
    _ticks++;
    if (period == null) {
      _active = false;
    } else {
      due = due.add(period!);
      seq = clock._seq++;
    }
    _callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => _ticks;
}
