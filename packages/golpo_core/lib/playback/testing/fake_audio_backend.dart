/// A simulated [AudioBackend] driven by a [FakeClock].
library;

import 'dart:async';

import '../audio_backend.dart';
import '../clock.dart';

/// One recorded call on a [FakeAudioBackend].
final class BackendCall {
  /// Creates a record of [name] with [args].
  const BackendCall(this.name, [this.args = const []]);

  /// Method name, for example `seek`.
  final String name;

  /// Arguments in call order.
  final List<Object?> args;

  @override
  bool operator ==(Object other) {
    if (other is! BackendCall || other.name != name) return false;
    if (other.args.length != args.length) return false;
    for (var i = 0; i < args.length; i++) {
      if (other.args[i] != args[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(name, Object.hashAll(args));

  @override
  String toString() => '$name(${args.join(', ')})';
}

/// Simulates playback against a [Clock] (normally a `FakeClock`).
///
/// While playing and ready, the position advances at the set speed as the
/// clock advances; at a file's end it moves to the next file and, after the
/// last, becomes `completed`. Streams are synchronous, so events are visible
/// as soon as `FakeClock.advance` returns. Test controls:
/// [simulateBuffering], [reportDuration], [injectError], [missingLocations],
/// and [gate] with [callsInFlight] and [maxCallsInFlight] for ordering races.
final class FakeAudioBackend implements UpdatableAudioBackend {
  /// Creates a backend on [clock].
  ///
  /// [durations] gives the decoded length per source location; any other file
  /// lasts [defaultDuration]. Files in [missingLocations] fail with
  /// `fileMissing` whenever they are entered. Position events come every
  /// [tickInterval] while sound is produced.
  FakeAudioBackend(
    this.clock, {
    Map<String, Duration> durations = const {},
    this.defaultDuration = const Duration(minutes: 10),
    Set<String> missingLocations = const {},
    this.tickInterval = const Duration(milliseconds: 200),
    this.maxVolume = 1.0,
  }) : _durationByLocation = Map.of(durations),
       missingLocations = Set.of(missingLocations);

  /// The clock that drives the simulation.
  final Clock clock;

  /// Length of a file not listed in the constructor's `durations`.
  final Duration defaultDuration;

  /// Locations that fail with `fileMissing` when entered. Mutable.
  final Set<String> missingLocations;

  /// How often [positions] emits while sound is produced.
  final Duration tickInterval;

  @override
  final double maxVolume;

  /// Every call made, in order.
  final List<BackendCall> calls = [];

  /// Test hook for races. When set, every call except [dispose] is recorded
  /// and its arguments checked as usual, then waits for the returned future
  /// before it takes effect (and before its own future completes), as a slow
  /// platform player would. Null (the default) applies calls at once.
  Future<void> Function(BackendCall call)? gate;

  /// Calls that have started and not finished taking effect.
  int get callsInFlight => _inFlight;

  /// The largest [callsInFlight] seen; above 1 means calls overlapped.
  int get maxCallsInFlight => _maxInFlight;

  int _inFlight = 0;
  int _maxInFlight = 0;

  final Map<String, Duration> _durationByLocation;
  final _statuses = StreamController<BackendStatus>.broadcast(sync: true);
  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _indexes = StreamController<int>.broadcast(sync: true);
  final _durations = StreamController<FileDuration>.broadcast(sync: true);
  final _errors = StreamController<BackendError>.broadcast(sync: true);

  List<BackendSource> _sources = const [];
  List<Duration> _fileDurations = const [];
  BackendStatus _status = BackendStatus.idle;
  int _index = 0;
  Duration _pos = Duration.zero;
  DateTime _lastSync = DateTime.utc(2026);
  double _speed = 1.0;
  double _volume = 1.0;
  bool _disposed = false;
  Timer? _tick;
  Timer? _end;

  /// The speed last set.
  double get speed => _speed;

  /// The volume last set.
  double get volume => _volume;

  /// The loaded sources (empty when idle).
  List<BackendSource> get sources => List.unmodifiable(_sources);

  /// The calls with the given [name].
  List<BackendCall> callsNamed(String name) => [
    for (final c in calls)
      if (c.name == name) c,
  ];

  @override
  BackendStatus get status => _status;
  @override
  Stream<BackendStatus> get statuses => _statuses.stream;
  @override
  Stream<Duration> get positions => _positions.stream;
  @override
  int get currentIndex => _index;
  @override
  Stream<int> get currentIndexes => _indexes.stream;
  @override
  Stream<FileDuration> get durations => _durations.stream;
  @override
  Stream<BackendError> get errors => _errors.stream;

  @override
  Duration get position {
    if (!_status.isSounding) return _pos;
    final media = _mediaSince(clock.now());
    final end = _fileDurations[_index];
    final p = _pos + media;
    return p > end ? end : p;
  }

  Duration _mediaSince(DateTime now) => Duration(
    microseconds: ((now.difference(_lastSync)).inMicroseconds * _speed).round(),
  );

  void _checkLive() {
    if (_disposed) throw StateError('The backend is disposed.');
  }

  void _checkLoaded() {
    _checkLive();
    if (_sources.isEmpty) throw StateError('Nothing is loaded.');
  }

  /// Applies [effect] for [call]: at once (synchronously, before the first
  /// await) without a [gate], otherwise after the gate's future completes.
  Future<void> _apply(BackendCall call, void Function() effect) async {
    _inFlight++;
    if (_inFlight > _maxInFlight) _maxInFlight = _inFlight;
    try {
      final g = gate;
      if (g != null) {
        await g(call);
        _checkLive();
      }
      effect();
    } finally {
      _inFlight--;
    }
  }

  @override
  Future<void> load(
    List<BackendSource> sources, {
    int index = 0,
    Duration position = Duration.zero,
  }) async {
    _checkLive();
    final call = BackendCall('load', [List.of(sources), index, position]);
    calls.add(call);
    if (sources.isEmpty) throw ArgumentError.value(sources, 'sources');
    RangeError.checkValidIndex(index, sources, 'index');
    await _apply(call, () {
      _stopTimers();
      _sources = List.of(sources);
      _fileDurations = [
        for (final s in sources)
          _durationByLocation[s.location] ?? defaultDuration,
      ];
      _setStatus(const BackendStatus(BackendPhase.loading));
      for (var i = 0; i < _fileDurations.length; i++) {
        _durations.add(FileDuration(i, _fileDurations[i]));
      }
      _lastSync = clock.now();
      _enter(index, _clamp(position, index));
      _indexes.add(_index);
      _positions.add(_pos);
    });
  }

  /// Moves into file [i] at [at]; fails the file when it is missing.
  void _enter(int i, Duration at) {
    _index = i;
    _pos = at;
    if (missingLocations.contains(_sources[i].location)) {
      _fail(
        BackendError(
          BackendErrorKind.fileMissing,
          fileIndex: i,
          message: _sources[i].location,
        ),
      );
    } else {
      _setStatus(
        BackendStatus(
          _status.phase == BackendPhase.buffering
              ? BackendPhase.buffering
              : BackendPhase.ready,
          playing: _status.playing,
        ),
      );
    }
  }

  Duration _clamp(Duration d, int index) {
    final max = _fileDurations[index];
    if (d.isNegative) return Duration.zero;
    return d > max ? max : d;
  }

  void _fail(BackendError error) {
    _stopTimers();
    _setStatus(const BackendStatus(BackendPhase.failed));
    _errors.add(error);
  }

  void _setStatus(BackendStatus s) {
    if (s == _status) return;
    _status = s;
    _statuses.add(s);
  }

  /// Brings the position up to the clock, handing over between files.
  void _advance() {
    final now = clock.now();
    if (_status.isSounding) {
      var media = _mediaSince(now);
      while (true) {
        var remaining = _fileDurations[_index] - _pos;
        if (remaining.isNegative) remaining = Duration.zero;
        if (media < remaining) {
          _pos += media;
          break;
        }
        media -= remaining;
        if (_index == _sources.length - 1) {
          _pos = _fileDurations[_index];
          _stopTimers();
          _setStatus(const BackendStatus(BackendPhase.completed));
          break;
        }
        _enter(_index + 1, Duration.zero);
        _indexes.add(_index);
        if (!_status.isSounding) break;
      }
    }
    _lastSync = now;
  }

  void _onTick() {
    _advance();
    _positions.add(_pos);
    _scheduleEnd();
  }

  void _startTicking() {
    _tick ??= clock.scheduleRepeating(tickInterval, _onTick);
    _scheduleEnd();
  }

  void _scheduleEnd() {
    _end?.cancel();
    _end = null;
    if (!_status.isSounding) return;
    var remaining = _fileDurations[_index] - _pos;
    if (remaining.isNegative) remaining = Duration.zero;
    final real = Duration(
      microseconds: (remaining.inMicroseconds / _speed).ceil(),
    );
    _end = clock.schedule(real, _onTick);
  }

  void _stopTimers() {
    _tick?.cancel();
    _tick = null;
    _end?.cancel();
    _end = null;
  }

  void _refreshTimers() {
    if (_status.isSounding) {
      _startTicking();
    } else {
      _stopTimers();
    }
  }

  @override
  Future<void> play() async {
    _checkLoaded();
    const call = BackendCall('play');
    calls.add(call);
    await _apply(call, () {
      if (_sources.isEmpty) return;
      final phase = _status.phase;
      if (phase == BackendPhase.completed || phase == BackendPhase.failed) {
        return;
      }
      _advance();
      _setStatus(BackendStatus(phase, playing: true));
      _lastSync = clock.now();
      _refreshTimers();
    });
  }

  @override
  Future<void> pause() async {
    _checkLive();
    const call = BackendCall('pause');
    calls.add(call);
    await _apply(call, () {
      if (_sources.isEmpty) return;
      _advance();
      _setStatus(BackendStatus(_status.phase));
      _refreshTimers();
    });
  }

  @override
  Future<void> seek(int index, Duration position) async {
    _checkLoaded();
    final call = BackendCall('seek', [index, position]);
    calls.add(call);
    RangeError.checkValidIndex(index, _sources, 'index');
    await _apply(call, () {
      // A gated seek may find the list replaced or unloaded meanwhile.
      if (index >= _sources.length) return;
      _advance();
      final wasIndex = _index;
      final phase = _status.phase;
      if (phase == BackendPhase.completed || phase == BackendPhase.failed) {
        _setStatus(const BackendStatus(BackendPhase.ready));
      }
      _lastSync = clock.now();
      _enter(index, _clamp(position, index));
      if (_index != wasIndex) _indexes.add(_index);
      _positions.add(_pos);
      _refreshTimers();
    });
  }

  @override
  Future<void> updateSources(List<BackendSource> sources) async {
    _checkLoaded();
    final call = BackendCall('updateSources', [List.of(sources)]);
    calls.add(call);
    if (sources.length < _sources.length) {
      throw ArgumentError.value(sources, 'sources', 'shorter than the list');
    }
    await _apply(call, () {
      // A gated update may find the list replaced or unloaded meanwhile.
      if (_sources.isEmpty || sources.length < _sources.length) return;
      _advance();
      final old = _fileDurations;
      _sources = List.of(sources);
      _fileDurations = [
        for (var i = 0; i < sources.length; i++)
          i == _index
              ? old[i]
              : _durationByLocation[sources[i].location] ?? defaultDuration,
      ];
      for (var i = 0; i < sources.length; i++) {
        if (i >= old.length || old[i] != _fileDurations[i]) {
          _durations.add(FileDuration(i, _fileDurations[i]));
        }
      }
      _scheduleEnd();
    });
  }

  @override
  Future<void> setSpeed(double speed) async {
    _checkLive();
    final call = BackendCall('setSpeed', [speed]);
    calls.add(call);
    if (speed <= 0) throw ArgumentError.value(speed, 'speed');
    await _apply(call, () {
      _advance();
      _speed = speed;
      _scheduleEnd();
    });
  }

  @override
  Future<void> setVolume(double volume) async {
    _checkLive();
    final call = BackendCall('setVolume', [volume]);
    calls.add(call);
    if (volume < 0 || volume > maxVolume) {
      throw ArgumentError.value(volume, 'volume');
    }
    await _apply(call, () => _volume = volume);
  }

  @override
  Future<void> stop() async {
    _checkLive();
    const call = BackendCall('stop');
    calls.add(call);
    await _apply(call, () {
      _stopTimers();
      _sources = const [];
      _fileDurations = const [];
      _index = 0;
      _pos = Duration.zero;
      _setStatus(BackendStatus.idle);
    });
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    calls.add(const BackendCall('dispose'));
    _stopTimers();
    _disposed = true;
    await _statuses.close();
    await _positions.close();
    await _indexes.close();
    await _durations.close();
    await _errors.close();
  }

  // Test controls.

  /// Enters or leaves buffering. While buffering the position stands still;
  /// the play intent is kept.
  void simulateBuffering(bool buffering) {
    _checkLoaded();
    _advance();
    final phase = _status.phase;
    if (buffering && phase == BackendPhase.ready) {
      _setStatus(
        BackendStatus(BackendPhase.buffering, playing: _status.playing),
      );
    } else if (!buffering && phase == BackendPhase.buffering) {
      _setStatus(BackendStatus(BackendPhase.ready, playing: _status.playing));
    }
    _lastSync = clock.now();
    _refreshTimers();
  }

  /// Makes the decoded duration of file [index] [duration] (a correction of
  /// what was first reported) and emits it.
  void reportDuration(int index, Duration duration) {
    _checkLoaded();
    RangeError.checkValidIndex(index, _sources, 'index');
    _advance();
    _fileDurations = List.of(_fileDurations)..[index] = duration;
    _durations.add(FileDuration(index, duration));
    _scheduleEnd();
  }

  /// Emits [error] and fails the backend (paused, `failed`).
  void injectError(BackendError error) {
    _checkLoaded();
    _advance();
    _fail(error);
  }
}
