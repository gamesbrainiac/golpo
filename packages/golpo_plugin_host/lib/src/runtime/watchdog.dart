/// The watchdog's building blocks (design D4, "Wall clock"; plugin-sandbox
/// spec, "Wall-clock call duration limit"): the clock it measures with
/// ([WatchdogClock], injectable so tests never sleep through a deadline),
/// the per-call deadline ([CallDeadline], paused while a host-owned sheet
/// waits for the user: `HostRequest.pauseForUser`, task 2.19) and the fault record every runtime
/// reports ([PluginFaultEvent], counted by task 2.8 and logged).
///
/// The watchdog itself runs inside `PluginRuntime` on the main isolate: it
/// arms a [CallDeadline] for every load and call, cancels through the
/// runtime's cancel path when one expires, abandons a worker that does not
/// confirm a cancel within [pluginCancelGrace], and leaves the runtime
/// unloaded after every limit fault so the next call recreates it.
library;

import 'dart:async';

import '../policy.dart';
import 'runtime_errors.dart';

/// Time as the watchdog sees it: a monotonic reading and one-shot timers.
abstract interface class WatchdogClock {
  /// Monotonic time since an arbitrary origin.
  Duration get now;

  /// Calls [callback] once after [duration] (unless the timer is
  /// cancelled first), like `Timer(duration, callback)`.
  Timer timer(Duration duration, void Function() callback);
}

/// The real clock: a [Stopwatch] and `dart:async` timers.
final class SystemWatchdogClock implements WatchdogClock {
  SystemWatchdogClock();

  final _watch = Stopwatch()..start();

  @override
  Duration get now => _watch.elapsed;

  @override
  Timer timer(Duration duration, void Function() callback) =>
      Timer(duration, callback);
}

/// What callers outside the runtime may see of a [CallDeadline]
/// (`PluginRuntime.deadlineOf`, `PluginScheduler.deadlineOf`): read only,
/// so nothing but the runtime can pause a running call's deadline, and it
/// does so only for a host request whose service asked
/// (`HostRequest.pauseForUser`), under [pluginUserWaitCap].
abstract interface class DeadlineStatus {
  /// The whole allowance.
  Duration get limit;

  /// Time left before it expires; frozen while [isPaused].
  Duration get remaining;

  /// Whether it is paused (a host-owned sheet waits for the user).
  bool get isPaused;

  /// Whether it passed.
  bool get hasExpired;

  /// Whether the load or call it guards has ended.
  bool get isStopped;
}

/// The wall-clock deadline of one load or call. Starts running when it is
/// created; the runtime stops it when the load or call ends, and it calls
/// its expiry handler at most once, only while running.
///
/// [pause] and [resume] are driven by the runtime while a host-owned sheet
/// waits for the user (task 2.19, `HostRequest.pauseForUser`): paused time
/// is not counted, and a resumed deadline continues from the time that was
/// left when it paused (never reset). Both are idempotent and do nothing
/// once the deadline has expired or stopped. The runtime bounds pauses by
/// [pluginUserWaitCap].
final class CallDeadline implements DeadlineStatus {
  /// A deadline of [limit] measured on [clock]; [onExpired] runs once when
  /// it passes.
  CallDeadline(this.limit, this._clock, this._onExpired) : _left = limit {
    _run();
  }

  /// The whole allowance, from the deadline table in `policy.dart`.
  @override
  final Duration limit;

  final WatchdogClock _clock;
  final void Function() _onExpired;

  /// Time left when the current running stretch started.
  Duration _left;

  /// Clock reading when the current running stretch started; null while
  /// paused, expired or stopped.
  Duration? _since;
  Timer? _timer;
  bool _paused = false;
  bool _expired = false;
  bool _stopped = false;

  /// Whether the deadline is paused.
  @override
  bool get isPaused => _paused;

  /// Whether it passed (the load or call was then cancelled with
  /// `plugin-fault` reason `timeout`).
  @override
  bool get hasExpired => _expired;

  /// Whether the load or call it guards has ended.
  @override
  bool get isStopped => _stopped;

  /// Time left before it expires (zero once expired).
  @override
  Duration get remaining {
    if (_expired) return Duration.zero;
    final since = _since;
    if (since == null) return _left;
    final left = _left - (_clock.now - since);
    return left.isNegative ? Duration.zero : left;
  }

  /// Stops counting time until [resume].
  void pause() {
    if (_paused || _expired || _stopped) return;
    _left = remaining;
    _since = null;
    _timer?.cancel();
    _timer = null;
    _paused = true;
  }

  /// Counts time again after [pause].
  void resume() {
    if (!_paused || _expired || _stopped) return;
    _paused = false;
    _run();
  }

  /// Called by the runtime when the load or call ended: the deadline never
  /// expires after this.
  void stop() {
    if (_stopped) return;
    _stopped = true;
    _since = null;
    _timer?.cancel();
    _timer = null;
  }

  void _run() {
    _since = _clock.now;
    _timer = _clock.timer(_left, _fire);
  }

  void _fire() {
    if (_paused || _expired || _stopped) return;
    _expired = true;
    _since = null;
    _timer = null;
    _onExpired();
  }
}

/// One plugin fault, reported to `PluginCallObserver.faulted` when a load
/// or call ends with a [PluginFault] (of any reason: `exception` and
/// `output-limit` as much as `timeout` or `cpu-limit`). User cancellations,
/// disposal and damaged bundles are not faults and are not reported.
final class PluginFaultEvent {
  const PluginFaultEvent({
    required this.pluginId,
    required this.fault,
    required this.runtimeDiscarded,
    required this.workerAbandoned,
    this.callId,
    this.entryPoint,
    this.hostDetected = false,
  });

  /// The verified manifest id of the runtime.
  final String pluginId;

  /// The call that faulted, or null for a load.
  final int? callId;

  /// The called entry point, or null for a load.
  final String? entryPoint;

  /// What the load or call failed with (the caller gets the same error).
  final PluginFault fault;

  /// Whether the runtime was freed: the next call (or load) starts a fresh
  /// runtime with the bundle re-hashed and re-evaluated. True after every
  /// limit fault (CPU, memory, stack, a timeout or cancel that interrupted
  /// running code, an abandoned worker) and when the worker died or broke
  /// the protocol; false for faults the runtime survives (a throw or
  /// rejection, a refused result, a timeout while waiting for the host).
  final bool runtimeDiscarded;

  /// Whether the worker did not confirm the cancel within
  /// [pluginCancelGrace] and was abandoned (implies [runtimeDiscarded]).
  final bool workerAbandoned;

  /// The `plugin-fault` reason.
  PluginFaultReason get reason => fault.reason;

  /// Whether the host found the violation itself after the call returned
  /// (the gateway refusing an invalid result, via
  /// `PluginScheduler.reportFault`): there is no call id, but it is not a
  /// load either.
  final bool hostDetected;

  /// Whether the fault ended a load rather than a call.
  bool get duringLoad => callId == null && !hostDetected;

  @override
  String toString() =>
      'PluginFaultEvent($pluginId, '
      '${duringLoad
          ? 'load'
          : hostDetected
          ? '$entryPoint (host)'
          : '$entryPoint #$callId'}, ${reason.wireName}'
      '${runtimeDiscarded ? ', discarded' : ''}'
      '${workerAbandoned ? ', abandoned' : ''})';
}
