/// The sleep timer: counts real time while audio plays, then pauses playback.
library;

import 'dart:async';

import 'clock.dart';
import 'playback_engine.dart';
import 'playback_state.dart';
import 'shake_source.dart';
import 'sleep_timer_window.dart';

/// The extension window before the end: a shake or tap in the last minute
/// extends the timer.
const Duration sleepExtendWindow = Duration(minutes: 1);

/// How long after the timer fired a shake or tap still resumes playback.
const Duration sleepResumeWindow = Duration(seconds: 30);

/// What an extension adds when no duration was chosen (end-of-chapter mode
/// has none; the spec is silent): the same 10 minutes as the Android
/// notification's "Add 10 min".
const Duration sleepDefaultExtension = Duration(minutes: 10);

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

/// What the timer counts towards.
enum SleepTimerMode {
  /// A fixed length of real time.
  duration,

  /// The end of the chapter that was current when the timer started. The
  /// countdown is the book time left in the chapter divided by the speed.
  endOfChapter,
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

  /// End of chapter was asked for with no book (or an empty one) loaded.
  noChapter,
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
    this.targetEnd,
    this.lastChosen,
    this.resumeUntil,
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
        targetEnd: json['targetEndMicros'] == null
            ? null
            : Duration(microseconds: json['targetEndMicros']! as int),
        lastChosen: json['lastChosenMicros'] == null
            ? null
            : Duration(microseconds: json['lastChosenMicros']! as int),
        resumeUntil: json['resumeUntilMicros'] == null
            ? null
            : DateTime.fromMicrosecondsSinceEpoch(
                json['resumeUntilMicros']! as int,
                isUtc: true,
              ),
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

  /// End-of-chapter mode: the book position where the timer stops playback
  /// (the end of the target chapter); null in duration mode.
  final Duration? targetEnd;

  /// The duration a shake or tap adds, and the length of the timer a resume
  /// starts: the length last chosen (for end of chapter, which has none,
  /// [sleepDefaultExtension]). Null when no timer was started.
  final Duration? lastChosen;

  /// While the timer is expired: the instant (UTC) until which a shake or
  /// tap still resumes playback; null otherwise.
  final DateTime? resumeUntil;

  /// Whether a timer is running.
  bool get isRunning => status == SleepTimerStatus.running;

  /// A JSON-ready map.
  Map<String, Object?> toJson() => {
    'status': status.name,
    'mode': mode.name,
    'totalMicros': total.inMicroseconds,
    'remainingMicros': remaining.inMicroseconds,
    if (targetEnd != null) 'targetEndMicros': targetEnd!.inMicroseconds,
    if (lastChosen != null) 'lastChosenMicros': lastChosen!.inMicroseconds,
    if (resumeUntil != null)
      'resumeUntilMicros': resumeUntil!.toUtc().microsecondsSinceEpoch,
  };

  @override
  bool operator ==(Object other) =>
      other is SleepTimerState &&
      other.status == status &&
      other.mode == mode &&
      other.total == total &&
      other.remaining == remaining &&
      other.counting == counting &&
      other.targetEnd == targetEnd &&
      other.lastChosen == lastChosen &&
      other.resumeUntil == resumeUntil;

  @override
  int get hashCode => Object.hash(
    status,
    mode,
    total,
    remaining,
    counting,
    targetEnd,
    lastChosen,
    resumeUntil,
  );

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
/// when playback plays; status `playing` counts, and so does `waiting` (for
/// a download) in duration mode, but not `buffering`; the end-of-chapter
/// mode follows the audio position, so only `playing` moves it; starting a
/// timer replaces a running one.
final class SleepTimer {
  /// Creates a timer driven by [engine]'s play state and [clock].
  SleepTimer({
    required PlaybackEngine engine,
    required this.clock,
    this.expiry = _pauseNow,
    this.tick = const Duration(seconds: 1),
    this.fadeOut = true,
    this.shakeToExtend = true,
    this.autoWindow,
    ShakeSource? shakes,
    this.playedSpeed,
  }) : _engine = engine {
    _playing = _counts(engine.state.status);
    _session = engine.state.status == PlaybackStatus.playing;
    _subscription = engine.states.listen(_onEngineState);
    _shakeSubscription = shakes?.shakes.listen((_) => _onShake());
  }

  /// The speed the output really plays at when the listener chose `chosen`: a
  /// Cast speaker may not go as fast, and the end of the chapter then comes
  /// later. Null: the chosen speed.
  final double Function(double chosen)? playedSpeed;

  double _speedOf(PlaybackState s) => playedSpeed?.call(s.speed) ?? s.speed;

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

  /// Whether a shake from the [ShakeSource] extends the timer or resumes
  /// playback (the "shake to extend" setting, on by default). It gates
  /// shakes only: [extend] (the tap) works either way.
  bool shakeToExtend;

  /// The auto-activate window (null or disabled: off). When playback starts
  /// inside it and no timer runs, a timer of [SleepTimerWindow.duration]
  /// starts; the window is tested against `clock.now()` read as local wall
  /// time ([SystemClock] returns local time).
  ///
  /// Judgement calls: every transition to playing counts (button, media key,
  /// auto-play of the next book, resume after a pause), but a pause, stop,
  /// end of book or error ends the "play session", so a stall (buffering)
  /// does not. A user's cancel is respected for the rest of the session and
  /// the next start re-arms. A running timer is left alone; an expired one
  /// does not block a new auto-start.
  SleepTimerWindow? autoWindow;

  final PlaybackEngine _engine;
  bool _session = false;
  bool _resuming = false;
  Timer? _fadeStart;
  Timer? _fadeTicker;
  bool _fading = false;
  final _controller = StreamController<SleepTimerState>.broadcast();
  late final StreamSubscription<PlaybackState> _subscription;
  StreamSubscription<void>? _shakeSubscription;
  Duration? _lastChosen;
  DateTime? _resumeUntil;
  Future<void> _finishing = Future.value();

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
    _startChosen(Duration(minutes: minutes));
  }

  /// Starts a custom length. Throws [SleepTimerException] (and starts
  /// nothing, leaving a running timer alone) when out of 1 to 720.
  void startCustom(int minutes) => _startChosen(validateCustom(minutes));

  void _startChosen(Duration length) => _start(length, chosen: length);

  /// Starts the end-of-chapter timer: it stops playback when the chapter
  /// that is current now ends (the end of the book in the last chapter; a
  /// book without chapter data has one fallback chapter, so it ends with the
  /// book or file). [remaining] is the book time left in the chapter divided
  /// by the speed, so a speed change, a seek or a pause updates it while the
  /// target position stays; the fade runs over the last 30 real seconds.
  ///
  /// Judgement calls: a seek or chapter button that lands in another chapter
  /// (or on the end of the target) moves the target to the end of the chapter
  /// now current, since the user chose "this chapter"; playback that simply
  /// runs to the boundary expires (a position jump of more than
  /// [chapterJumpTolerance] from where playing should be counts as a seek).
  /// The pause happens when the timer's own clock reaches the boundary, at
  /// most one position update (about 200 ms) from the exact end and never
  /// past it. Throws [SleepTimerException] (`noChapter`) without a book.
  void startEndOfChapter() {
    if (_disposed) throw StateError('SleepTimer is disposed');
    final s = _engine.state;
    final timeline = s.timeline;
    if (timeline == null || timeline.total <= Duration.zero) {
      throw const SleepTimerException(
        SleepTimerErrorKind.noChapter,
        'Start a book to use End of chapter.',
      );
    }
    _setTarget(s);
    _start(
      _realLeft(s.position, _targetEnd, _speedOf(s)),
      mode: SleepTimerMode.endOfChapter,
      anchor: s,
      chosen: sleepDefaultExtension,
    );
  }

  /// A step in the reported position larger than this is a seek, not coarse
  /// position updates.
  static const Duration chapterJumpTolerance = Duration(seconds: 2);

  Duration _targetStart = Duration.zero;
  Duration _targetEnd = Duration.zero;
  Duration _anchorPosition = Duration.zero;
  double _anchorSpeed = 1;

  static Duration _realLeft(Duration position, Duration end, double speed) {
    final left = end - position;
    if (left <= Duration.zero) return Duration.zero;
    return Duration(microseconds: (left.inMicroseconds / speed).round());
  }

  void _setTarget(PlaybackState s) {
    final chapter = s.timeline?.chapterAt(s.position);
    _targetStart = chapter?.start ?? Duration.zero;
    _targetEnd = chapter?.end ?? s.total;
  }

  void _onShake() {
    if (shakeToExtend) unawaited(extend());
  }

  /// Extends the running timer or resumes after expiry; the tap action and
  /// (when [shakeToExtend] is on) a shake both call it. Returns whether it
  /// did anything.
  ///
  /// While a timer runs, only in its last [sleepExtendWindow] (the spec's
  /// "last minute"), it adds [SleepTimerState.lastChosen] (end of chapter,
  /// which has no chosen length, adds [sleepDefaultExtension] and turns into
  /// a duration timer); any fade is cancelled at once and starts again over
  /// the last 30 seconds of the longer timer. Within [sleepResumeWindow]
  /// after the timer fired it plays again and starts a new timer of the last
  /// chosen length. Anywhere else it does nothing.
  ///
  /// iOS: a suspended app gets no shake, so nothing arrives there (the
  /// shake source delivers nothing); this class has no platform rule.
  Future<bool> extend() async {
    if (_disposed) return false;
    final add = _lastChosen;
    if (add == null) return false;
    if (_state.isRunning) {
      if (_remainingNow() > sleepExtendWindow) return false;
      _extendRunning(add);
      return true;
    }
    final until = _resumeUntil;
    if (_state.status != SleepTimerStatus.expired ||
        until == null ||
        clock.now().toUtc().isAfter(until)) {
      return false;
    }
    _resumeUntil = null;
    await _finishing;
    if (_disposed || _state.status != SleepTimerStatus.expired) return false;
    _resuming = true;
    try {
      await _engine.play();
    } finally {
      _resuming = false;
    }
    if (_disposed || _state.status != SleepTimerStatus.expired) return false;
    _start(add, chosen: add);
    return true;
  }

  /// Adds [add] to a running timer, whenever it is (the countdown
  /// notification's "Add 10 min"; [extend] is limited to the last minute).
  /// Any fade is cancelled at once and starts again over the last 30 seconds
  /// of the longer timer; an end-of-chapter timer turns into a duration
  /// timer. Returns false, changing nothing, when no timer runs, when
  /// [add] is not positive or when the result would pass the longest custom
  /// timer ([maxCustomSleepMinutes]).
  bool addTime(Duration add) {
    if (_disposed || !_state.isRunning || add <= Duration.zero) return false;
    if (_remainingNow() + add >
        const Duration(minutes: maxCustomSleepMinutes)) {
      return false;
    }
    _extendRunning(add);
    return true;
  }

  void _extendRunning(Duration add) {
    final wasCounting = _countingSince != null;
    final left = _remainingNow() + add;
    _stopTimers();
    _restoreGain();
    _checkpoint = left;
    _countingSince = null;
    _state = SleepTimerState(
      status: SleepTimerStatus.running,
      total: _state.total + add,
      remaining: left,
      lastChosen: _lastChosen,
    );
    if (wasCounting) {
      _countingSince = clock.now();
      _expiryTimer = clock.schedule(_checkpoint, _onDue);
      _ticker = clock.scheduleRepeating(tick, _onTick);
      _scheduleFade();
    }
    _emit();
  }

  /// Stops the timer without pausing playback.
  void cancel() {
    if (_disposed || _state.status == SleepTimerStatus.idle) return;
    _stopTimers();
    _restoreGain();
    _countingSince = null;
    _lastChosen = null;
    _resumeUntil = null;
    _state = SleepTimerState.idle;
    _emit();
  }

  /// Cancels the timer and closes [states].
  Future<void> dispose() async {
    if (_disposed) return;
    _stopTimers();
    _restoreGain();
    _disposed = true;
    await _shakeSubscription?.cancel();
    await _subscription.cancel();
    await _controller.close();
  }

  void _start(
    Duration total, {
    SleepTimerMode mode = SleepTimerMode.duration,
    PlaybackState? anchor,
    required Duration chosen,
  }) {
    if (_disposed) throw StateError('SleepTimer is disposed');
    _stopTimers();
    _restoreGain();
    _checkpoint = total;
    _countingSince = null;
    _lastChosen = chosen;
    _resumeUntil = null;
    if (anchor != null) {
      _anchorPosition = anchor.position;
      _anchorSpeed = _speedOf(anchor);
    }
    _state = SleepTimerState(
      status: SleepTimerStatus.running,
      mode: mode,
      total: total,
      remaining: total,
      targetEnd: mode == SleepTimerMode.endOfChapter ? _targetEnd : null,
      lastChosen: chosen,
    );
    _syncCounting();
    _emit();
  }

  void _onEngineState(PlaybackState s) {
    _trackSession(s);
    if (_state.isRunning && _state.mode == SleepTimerMode.endOfChapter) {
      _onChapterState(s);
      return;
    }
    final playing = _counts(s.status);
    if (playing == _playing) return;
    _playing = playing;
    _syncCounting();
    if (!_disposed && _state.isRunning) _emit();
  }

  /// Whether the duration countdown runs in [status]: while playing, and
  /// while waiting for a download (the listener asked for sound and may be
  /// asleep; the design does not say, so the timer keeps counting and its
  /// pause cancels the wait). Not while buffering.
  static bool _counts(PlaybackStatus status) =>
      status == PlaybackStatus.playing || status == PlaybackStatus.waiting;

  /// Starts the auto-activate timer when playback starts a new session.
  void _trackSession(PlaybackState s) {
    switch (s.status) {
      case PlaybackStatus.playing:
        if (_session) return;
        _session = true;
        final window = autoWindow;
        if (_resuming ||
            window == null ||
            _state.isRunning ||
            !window.contains(clock.now())) {
          return;
        }
        _playing = true;
        _start(window.duration, chosen: window.duration);
      case PlaybackStatus.buffering || PlaybackStatus.waiting:
        break;
      case PlaybackStatus.idle ||
          PlaybackStatus.loading ||
          PlaybackStatus.ready ||
          PlaybackStatus.paused ||
          PlaybackStatus.completed ||
          PlaybackStatus.error:
        _session = false;
    }
  }

  /// End-of-chapter mode: follows position, speed and play state of [s].
  void _onChapterState(PlaybackState s) {
    final now = clock.now();
    final wasPlaying = _playing;
    _playing = s.status == PlaybackStatus.playing;
    if (s.status == PlaybackStatus.completed && _targetEnd >= s.total) {
      _checkpoint = Duration.zero;
      _countingSince = null;
      _onDue();
      return;
    }
    // Position-driven, so it does not depend on how often (or how late)
    // updates arrive: a small step from the last report is playback, a big
    // one (or any move while not playing) is a seek or chapter button.
    final jumped =
        (s.position - _anchorPosition).abs() > chapterJumpTolerance ||
        (!wasPlaying && s.position != _anchorPosition);
    var resync = _playing != wasPlaying || _speedOf(s) != _anchorSpeed;
    if (jumped) {
      resync = true;
      if (s.position < _targetStart || s.position >= _targetEnd) {
        _setTarget(s);
        final left = _realLeft(s.position, _targetEnd, _speedOf(s));
        _state = SleepTimerState(
          status: SleepTimerStatus.running,
          mode: SleepTimerMode.endOfChapter,
          total: left,
          remaining: left,
          targetEnd: _targetEnd,
          lastChosen: _lastChosen,
        );
      }
    } else if (s.position >= _targetEnd) {
      _checkpoint = Duration.zero;
      _countingSince = null;
      _onDue();
      return;
    }
    _anchorPosition = s.position;
    if (resync) _resync(s, now);
  }

  /// Restarts the countdown from the reported position, speed and play
  /// state of [s].
  void _resync(PlaybackState s, DateTime now) {
    _stopTimers();
    _anchorPosition = s.position;
    _anchorSpeed = _speedOf(s);
    _checkpoint = _realLeft(s.position, _targetEnd, _speedOf(s));
    if (_fading && _checkpoint > _fadeWindow) _restoreGain();
    if (_playing) {
      _countingSince = now;
      _expiryTimer = clock.schedule(_checkpoint, _onDue);
      _ticker = clock.scheduleRepeating(tick, _onTick);
      _scheduleFade();
    } else {
      _countingSince = null;
    }
    _emit();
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
      targetEnd: _state.targetEnd,
      lastChosen: _lastChosen,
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
    _resumeUntil = clock.now().toUtc().add(sleepResumeWindow);
    _state = SleepTimerState(
      status: SleepTimerStatus.expired,
      mode: _state.mode,
      total: _state.total,
      targetEnd: _state.targetEnd,
      lastChosen: _lastChosen,
      resumeUntil: _resumeUntil,
    );
    _emit();
    _finishing = _finish();
    unawaited(_finishing);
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
