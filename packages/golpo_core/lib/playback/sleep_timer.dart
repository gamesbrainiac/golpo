/// The sleep timer: counts real time while audio plays, then pauses playback.
library;

import 'dart:async';

import 'clock.dart';
import 'playback_engine.dart';
import 'playback_state.dart';

/// The preset durations in minutes, exactly as the spec lists them.
const List<int> sleepTimerPresetMinutes = [5, 10, 15, 30, 45, 60];

/// Shortest custom duration in minutes.
const int minCustomSleepMinutes = 1;

/// Longest custom duration in minutes.
const int maxCustomSleepMinutes = 720;

/// The length of the fade-out before the timer ends (a shorter timer fades
/// over its whole length).
const Duration sleepFadeDuration = Duration(seconds: 30);

/// How often the fade lowers the gain: linear steps of one second.
const Duration sleepFadeStep = Duration(seconds: 1);

/// What the timer counts towards. Later tasks add `endOfChapter` (4.3).
enum SleepTimerMode {
  /// A fixed length of real time.
  duration,
}

/// Where the timer is.
enum SleepTimerStatus {
  /// No timer was started, or it was cancelled.
  idle,

  /// A timer exists; it counts only while [SleepTimerState.counting].
  running,

  /// The timer ran out and the expiry action ran.
  expired,
}

/// Why a custom duration was rejected.
enum SleepTimerErrorKind {
  /// Below [minCustomSleepMinutes].
  tooShort,

  /// Above [maxCustomSleepMinutes].
  tooLong,
}

/// A rejected duration; [message] is fit to show to the user.
final class SleepTimerException implements Exception {
  /// Creates the error.
  const SleepTimerException(this.kind, this.message);

  /// What was wrong.
  final SleepTimerErrorKind kind;

  /// The user-facing wording.
  final String message;

  @override
  String toString() => 'SleepTimerException(${kind.name}): $message';
}

/// An immutable snapshot of the timer. Serialisable so a later task can
/// persist and restore it ([toJson], [SleepTimerState.fromJson]).
final class SleepTimerState {
  /// Creates a state.
  const SleepTimerState({
    required this.status,
    this.mode = SleepTimerMode.duration,
    this.total = Duration.zero,
    this.remaining = Duration.zero,
    this.counting = false,
  });

  /// The state of no timer.
  static const SleepTimerState idle = SleepTimerState(
    status: SleepTimerStatus.idle,
  );

  /// Restores a state written by [toJson]; the state is never `counting`
  /// (counting resumes when playback plays).
  factory SleepTimerState.fromJson(Map<String, Object?> json) =>
      SleepTimerState(
        status: SleepTimerStatus.values.byName(json['status']! as String),
        mode: SleepTimerMode.values.byName(json['mode']! as String),
        total: Duration(microseconds: json['totalMicros']! as int),
        remaining: Duration(microseconds: json['remainingMicros']! as int),
      );

  /// Idle, running or expired.
  final SleepTimerStatus status;

  /// What the timer counts towards.
  final SleepTimerMode mode;

  /// The length chosen when the timer started.
  final Duration total;

  /// Real time left; zero once expired.
  final Duration remaining;

  /// Whether the countdown is moving now (running and audio playing).
  final bool counting;

  /// Whether a timer is running.
  bool get isRunning => status == SleepTimerStatus.running;

  /// A JSON-ready map.
  Map<String, Object?> toJson() => {
    'status': status.name,
    'mode': mode.name,
    'totalMicros': total.inMicroseconds,
    'remainingMicros': remaining.inMicroseconds,
  };

  @override
  bool operator ==(Object other) =>
      other is SleepTimerState &&
      other.status == status &&
      other.mode == mode &&
      other.total == total &&
      other.remaining == remaining &&
      other.counting == counting;

  @override
  int get hashCode => Object.hash(status, mode, total, remaining, counting);

  @override
  String toString() =>
      'SleepTimerState(${status.name}, ${mode.name}, $remaining of $total'
      '${counting ? ', counting' : ''})';
}

/// What happens when the timer runs out, after the fade (if any) reached
/// silence. The default pauses the engine; the gain is restored afterwards.
typedef SleepTimerExpiry = Future<void> Function(PlaybackEngine engine);

Future<void> _pauseNow(PlaybackEngine engine) => engine.pause();

/// Counts down real (wall-clock) time while the engine plays.
///
/// Pausing playback pauses the countdown and resuming continues it; the
/// playback speed never changes the rate. Remaining time is computed from
/// the [Clock] reading at each checkpoint, not by counting ticks, so late or
/// missing ticks do not drift it. A clock that jumps backwards counts as no
/// time passed (the [Clock] contract only offers wall time, which may also
/// jump forward; that counts as elapsed).
///
/// Judgement calls: a timer started while playback is paused begins counting
/// when playback plays; only status `playing` counts (not `buffering`);
/// starting a timer replaces a running one.
final class SleepTimer {
  /// Creates a timer driven by [engine]'s play state and [clock].
  SleepTimer({
    required PlaybackEngine engine,
    required this.clock,
    this.expiry = _pauseNow,
    this.tick = const Duration(seconds: 1),
    this.fadeOut = true,
  }) : _engine = engine {
    _playing = engine.state.status == PlaybackStatus.playing;
    _subscription = engine.states.listen(_onEngineState);
  }

  /// The clock the countdown reads.
  final Clock clock;

  /// What runs when the timer ends; see [SleepTimerExpiry].
  final SleepTimerExpiry expiry;

  /// How often [states] reports while counting.
  final Duration tick;

  /// Whether the last [sleepFadeDuration] fades the player's gain to silence
  /// before the pause (the "fade out" setting, on by default). Read when a
  /// fade step runs and when the timer ends; turning it off mid-fade
  /// restores the gain.
  bool fadeOut;

  final PlaybackEngine _engine;
  Timer? _fadeStart;
  Timer? _fadeTicker;
  bool _fading = false;
  final _controller = StreamController<SleepTimerState>.broadcast();
  late final StreamSubscription<PlaybackState> _subscription;

  SleepTimerState _state = SleepTimerState.idle;
  bool _playing = false;
  Duration _checkpoint = Duration.zero;
  DateTime? _countingSince;
  Timer? _expiryTimer;
  Timer? _ticker;
  bool _disposed = false;

  /// The current snapshot, with the remaining time as of now.
  SleepTimerState get state => _snapshot();

  /// Real time left (zero when no timer runs).
  Duration get remaining => state.remaining;

  /// Snapshots as the countdown moves, and on start, cancel and expiry.
  Stream<SleepTimerState> get states => _controller.stream;

  /// Checks a custom length in minutes and returns it as a [Duration].
  /// Throws [SleepTimerException] when out of 1 to 720.
  static Duration validateCustom(int minutes) {
    if (minutes < minCustomSleepMinutes) {
      throw const SleepTimerException(
        SleepTimerErrorKind.tooShort,
        'Enter at least 1 minute.',
      );
    }
    if (minutes > maxCustomSleepMinutes) {
      throw const SleepTimerException(
        SleepTimerErrorKind.tooLong,
        'Enter at most 720 minutes.',
      );
    }
    return Duration(minutes: minutes);
  }

  /// Starts a preset; [minutes] must be one of [sleepTimerPresetMinutes].
  void startPreset(int minutes) {
    if (!sleepTimerPresetMinutes.contains(minutes)) {
      throw ArgumentError.value(
        minutes,
        'minutes',
        'must be one of $sleepTimerPresetMinutes',
      );
    }
    _start(Duration(minutes: minutes));
  }

  /// Starts a custom length. Throws [SleepTimerException] (and starts
  /// nothing, leaving a running timer alone) when out of 1 to 720.
  void startCustom(int minutes) => _start(validateCustom(minutes));

  /// Stops the timer without pausing playback.
  void cancel() {
    if (_disposed || _state.status == SleepTimerStatus.idle) return;
    _stopTimers();
    _restoreGain();
    _countingSince = null;
    _state = SleepTimerState.idle;
    _emit();
  }

  /// Cancels the timer and closes [states].
  Future<void> dispose() async {
    if (_disposed) return;
    _stopTimers();
    _restoreGain();
    _disposed = true;
    await _subscription.cancel();
    await _controller.close();
  }

  void _start(Duration total) {
    if (_disposed) throw StateError('SleepTimer is disposed');
    _stopTimers();
    _restoreGain();
    _checkpoint = total;
    _countingSince = null;
    _state = SleepTimerState(
      status: SleepTimerStatus.running,
      total: total,
      remaining: total,
    );
    _syncCounting();
    _emit();
  }

  void _onEngineState(PlaybackState s) {
    final playing = s.status == PlaybackStatus.playing;
    if (playing == _playing) return;
    _playing = playing;
    _syncCounting();
    if (!_disposed && _state.isRunning) _emit();
  }

  /// Settles the remaining time and starts or stops the countdown to match
  /// the play state.
  void _syncCounting() {
    if (!_state.isRunning) return;
    final shouldCount = _playing;
    final isCounting = _countingSince != null;
    if (shouldCount == isCounting) return;
    if (shouldCount) {
      _countingSince = clock.now();
      _expiryTimer = clock.schedule(_checkpoint, _onDue);
      _ticker = clock.scheduleRepeating(tick, _onTick);
      _scheduleFade();
    } else {
      _checkpoint = _remainingNow();
      _countingSince = null;
      _stopTimers();
    }
  }

  Duration _remainingNow() {
    final since = _countingSince;
    if (since == null) return _checkpoint;
    var elapsed = clock.now().difference(since);
    if (elapsed.isNegative) elapsed = Duration.zero;
    final left = _checkpoint - elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  SleepTimerState _snapshot() {
    if (!_state.isRunning) return _state;
    return SleepTimerState(
      status: SleepTimerStatus.running,
      mode: _state.mode,
      total: _state.total,
      remaining: _remainingNow(),
      counting: _countingSince != null,
    );
  }

  void _onTick() {
    if (!_state.isRunning) return;
    if (_remainingNow() <= Duration.zero) {
      _onDue();
    } else {
      _emit();
    }
  }

  void _onDue() {
    if (!_state.isRunning) return;
    if (_remainingNow() > Duration.zero) {
      // Fired early (the clock moved back); wait out the rest.
      _expiryTimer?.cancel();
      _expiryTimer = clock.schedule(_remainingNow(), _onDue);
      return;
    }
    _stopTimers();
    _countingSince = null;
    _checkpoint = Duration.zero;
    _state = SleepTimerState(
      status: SleepTimerStatus.expired,
      mode: _state.mode,
      total: _state.total,
    );
    _emit();
    unawaited(_finish());
  }

  /// Silences the fade (when one ran), stops playback through [expiry], then
  /// restores the gain so the next play is at full volume.
  Future<void> _finish() async {
    if (_fading) await _engine.setFadeGain(0);
    try {
      await expiry(_engine);
    } finally {
      _restoreGain();
    }
  }

  Duration get _fadeWindow =>
      _state.total < sleepFadeDuration ? _state.total : sleepFadeDuration;

  /// Arms the fade for the running countdown: at once when the time left is
  /// within the window, else when it gets there.
  void _scheduleFade() {
    if (!fadeOut || _fadeWindow <= Duration.zero) return;
    final untilFade = _remainingNow() - _fadeWindow;
    if (untilFade <= Duration.zero) {
      _startFade();
    } else {
      _fadeStart = clock.schedule(untilFade, _startFade);
    }
  }

  void _startFade() {
    if (!_state.isRunning || _countingSince == null) return;
    _fadeStart?.cancel();
    _fadeStart = null;
    _fadeTicker?.cancel();
    _fadeTicker = clock.scheduleRepeating(sleepFadeStep, _fadeStep);
    _fadeStep();
  }

  void _fadeStep() {
    if (!_state.isRunning || _countingSince == null) return;
    if (!fadeOut) {
      _restoreGain();
      return;
    }
    _fading = true;
    final window = _fadeWindow.inMicroseconds;
    final share = (_remainingNow().inMicroseconds / window).clamp(0.0, 1.0);
    unawaited(_engine.setFadeGain(share));
  }

  /// Ends any fade and gives the player its full gain back.
  void _restoreGain() {
    _fadeStart?.cancel();
    _fadeTicker?.cancel();
    _fadeStart = null;
    _fadeTicker = null;
    if (!_fading) return;
    _fading = false;
    unawaited(_engine.setFadeGain(1));
  }

  void _stopTimers() {
    _fadeStart?.cancel();
    _fadeTicker?.cancel();
    _fadeStart = null;
    _fadeTicker = null;
    _expiryTimer?.cancel();
    _ticker?.cancel();
    _expiryTimer = null;
    _ticker = null;
  }

  void _emit() {
    if (!_controller.isClosed) _controller.add(_snapshot());
  }
}
