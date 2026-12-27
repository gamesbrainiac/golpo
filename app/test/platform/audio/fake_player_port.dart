import 'dart:async';

import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart' show FakeClock;
import 'package:just_audio/just_audio.dart';

/// A scripted just_audio player on a [Clock] (a [FakeClock] in unit tests),
/// behaving like just_audio
/// 0.10 where [JustAudioBackend] depends on it:
///
/// - events are delivered asynchronously (like rxdart subjects), and the
///   getters are updated at once;
/// - `playing` stays true at the end of the playlist and after an error;
/// - a seek while idle is ignored (Android ignores it);
/// - a failed item leaves the player idle with an error code (Android type
///   0, "Source error");
/// - a second `setSources` while one is held interrupts the first with
///   [PlayerInterruptedException].
final class FakePlayerPort implements AudioPlayerPort {
  FakePlayerPort(
    this.clock, {
    this.durations = const {},
    this.defaultDuration = const Duration(seconds: 30),
    Set<String>? broken,
    this.supportsBoost = true,
    this.canOpen,
  }) : broken = broken ?? {};

  final Clock clock;

  /// Decoded length per path; others last [defaultDuration].
  final Map<String, Duration> durations;
  final Duration defaultDuration;

  /// Paths that fail when entered (missing or undecodable: the backend
  /// tells them apart by asking whether the file exists).
  final Set<String> broken;

  /// Whether the file at a path can be opened at this moment; every file
  /// but the [broken] ones when null.
  final bool Function(String path)? canOpen;

  @override
  final bool supportsBoost;

  /// Calls in order, for example `setSources([a, b], 1, 0:00:03.000000)`.
  final List<String> calls = [];

  /// When true, a seek takes effect without an event or a changed current
  /// item, like a platform whose report is still on its way.
  bool seekReportsLate = false;

  /// When set, `setSources` waits for this before taking effect.
  Completer<void>? holdLoads;

  final _events = StreamController<PlayerEvent>.broadcast();
  List<String> _paths = const [];
  PlaybackEvent _event = PlaybackEvent();
  bool _playing = false;
  double _speed = 1.0;
  double volume = 1.0;
  double boostDb = 0;
  Timer? _end;
  bool disposed = false;
  int _loads = 0;

  @override
  Stream<PlayerEvent> get playerEventStream => _events.stream;

  @override
  PlaybackEvent get playbackEvent => _event;

  @override
  bool get playing => _playing;

  @override
  Duration get position {
    if (_playing && _event.processingState == ProcessingState.ready) {
      final p =
          _event.updatePosition +
          clock.now().difference(_event.updateTime) * _speed;
      final d = _event.duration;
      return d != null && p > d ? d : p;
    }
    return _event.updatePosition;
  }

  Duration _lengthOf(int i) => durations[_paths[i]] ?? defaultDuration;

  /// Replaces the current event and tells listeners (asynchronously).
  void emit(PlaybackEvent event, {bool? playing}) {
    _event = event;
    if (playing != null) _playing = playing;
    _publish();
  }

  /// A raw event built from parts, for mapping tests.
  void emitState(
    ProcessingState state, {
    bool? playing,
    int? index,
    Duration? duration,
    int? errorCode,
  }) => emit(
    PlaybackEvent(
      processingState: state,
      updateTime: clock.now(),
      updatePosition: position,
      currentIndex: index ?? _event.currentIndex,
      duration: duration ?? _event.duration,
      errorCode: errorCode,
      errorMessage: errorCode == null ? null : 'Source error',
    ),
    playing: playing,
  );

  void _publish() {
    _scheduleEnd();
    if (!_events.isClosed) {
      _events.add(PlayerEvent(playbackEvent: _event, playing: _playing));
    }
  }

  void _enter(int index, Duration at, {ProcessingState? state}) {
    if (broken.contains(_paths[index]) ||
        !(canOpen?.call(_paths[index]) ?? true)) {
      _event = PlaybackEvent(
        processingState: ProcessingState.idle,
        updateTime: clock.now(),
        updatePosition: at,
        currentIndex: index,
        errorCode: 0,
        errorMessage: 'Source error',
      );
      return;
    }
    final length = _lengthOf(index);
    _event = PlaybackEvent(
      processingState: state ?? ProcessingState.ready,
      updateTime: clock.now(),
      updatePosition: at > length ? length : at,
      currentIndex: index,
      duration: length,
    );
  }

  void _scheduleEnd() {
    _end?.cancel();
    _end = null;
    final d = _event.duration;
    final i = _event.currentIndex;
    if (!_playing ||
        _event.processingState != ProcessingState.ready ||
        d == null ||
        i == null) {
      return;
    }
    final left = d - position;
    _end = clock.schedule(
      Duration(microseconds: (left.inMicroseconds / _speed).ceil()),
      () {
        _end = null;
        if (i + 1 < _paths.length) {
          _enter(i + 1, Duration.zero);
        } else {
          _event = _event.copyWith(
            processingState: ProcessingState.completed,
            updatePosition: d,
            updateTime: clock.now(),
          );
        }
        _publish();
      },
    );
  }

  @override
  Future<Duration?> setSources(
    List<String> paths, {
    required int initialIndex,
    required Duration initialPosition,
  }) async {
    calls.add('setSources($paths, $initialIndex, $initialPosition)');
    final load = ++_loads;
    _end?.cancel();
    _paths = List.of(paths);
    emit(
      PlaybackEvent(
        processingState: ProcessingState.loading,
        updateTime: clock.now(),
        updatePosition: initialPosition,
        currentIndex: initialIndex,
      ),
    );
    final hold = holdLoads;
    if (hold != null) await hold.future;
    if (load != _loads) throw PlayerInterruptedException('Loading interrupted');
    _enter(initialIndex, initialPosition);
    _publish();
    if (_event.errorCode != null) {
      throw PlayerException(_event.errorCode!, 'Source error', initialIndex);
    }
    return _event.duration;
  }

  @override
  Future<void> addSources(List<String> paths) async {
    calls.add('addSources($paths)');
    _paths = [..._paths, ...paths];
  }

  @override
  Future<void> replaceSourceAt(int index, String path) async {
    calls.add('replaceSourceAt($index, $path)');
    _paths = List.of(_paths)..[index] = path;
  }

  @override
  void play() {
    calls.add('play');
    if (_playing) return;
    _event = _event.copyWith(updatePosition: position, updateTime: clock.now());
    _playing = true;
    _publish();
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    if (!_playing) return;
    _event = _event.copyWith(updatePosition: position, updateTime: clock.now());
    _playing = false;
    _publish();
  }

  @override
  Future<void> seek(Duration position, {required int index}) async {
    calls.add('seek($index, $position)');
    if (_event.processingState == ProcessingState.idle) return;
    if (seekReportsLate) return;
    _enter(index, position);
    _publish();
  }

  @override
  Future<void> setSpeed(double speed) async {
    calls.add('setSpeed($speed)');
    _event = _event.copyWith(updatePosition: position, updateTime: clock.now());
    _speed = speed;
    _publish();
  }

  @override
  Future<void> setVolume(double volume) async {
    calls.add('setVolume($volume)');
    this.volume = volume;
  }

  @override
  Future<void> setBoostGain(double decibels) async {
    calls.add('setBoostGain(${decibels.toStringAsFixed(2)})');
    boostDb = decibels;
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    _end?.cancel();
    _playing = false;
    emit(PlaybackEvent(updateTime: clock.now()));
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    disposed = true;
    _end?.cancel();
    await _events.close();
  }
}
