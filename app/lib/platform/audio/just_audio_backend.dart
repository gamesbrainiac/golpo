import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo/platform/audio/spoken_audio_session.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:just_audio/just_audio.dart';

/// Creates the platform player; called once, at the first [AudioBackend.load].
typedef AudioPlayerPortFactory = AudioPlayerPort Function();

/// Tells synchronously whether a local file exists (used to tell a missing
/// file from an undecodable one when the player fails).
typedef LocalFileExists = bool Function(String path);

bool _ioExists(String path) => File(path).existsSync();

/// just_audio's error code for a load aborted by the platform (Android and
/// iOS `ERROR_ABORT`, "Connection aborted").
const int justAudioAbortCode = 10000000;

/// The [AudioBackend] over one just_audio player (see [JustAudioPlayerPort]
/// for gapless playlists, pitch and boost).
///
/// **Ownership.** The backend owns its player: it creates it lazily at the
/// first [load] (so nothing touches the platform before the user plays a
/// book, and never before the first frame) and releases it in [dispose].
/// Whoever creates the backend disposes it; the engine never does. The
/// audio_service handler of task 2.3 is expected to take over that role
/// (create the backend, hand it to the engine, dispose both).
///
/// **Audio session.** Configured once right before the first load by
/// [configureSession] (in the app `AudioSessionAdapter.prepare`, which also
/// owns activation and interruptions; [configureSpokenAudioSession] by
/// default).
///
/// **State mapping** (just_audio `ProcessingState` and `playing` to
/// [BackendStatus]):
///
/// | just_audio | backend |
/// |---|---|
/// | (nothing loaded) | `idle` |
/// | any, while a [load] is pending | `loading` (player events ignored) |
/// | `loading` | `loading` |
/// | `buffering` | `buffering` |
/// | `ready` | `ready` |
/// | `completed` (only after the last item; loop mode is off) | `completed`, the player is paused so a later seek does not resume by itself |
/// | `idle` with an error code | `failed` (player paused) |
/// | `idle` without an error code while loaded | unchanged (transient) |
///
/// `playing` is just_audio's play intent, forced false in `completed`,
/// `failed` and `idle`. just_audio's built-in interruption handling is off
/// (task 2.4): pauses for a call, another app taking focus or headphones
/// unplugged are engine commands (`AudioSessionController`), and a pause
/// the platform makes on its own still shows as `playing` false.
///
/// **Errors** ([BackendError], never thrown): `ERROR_ABORT` or a load
/// interrupted by the platform (not by a newer [load] or [stop]) is
/// `interrupted`; a failed local file that no longer exists is
/// `fileMissing`; a failed local file that exists is `decode`; anything else
/// (remote sources, platform exceptions) is `unknown`. The file index is the
/// player's current item at the failure (for a load failure the item it was
/// loading). The error is emitted before the `failed` status, so a listener
/// that reacts to the status already knows the kind.
///
/// **Generation guard.** Every [load], [stop] and [dispose] starts a new
/// generation. Player events are ignored while a load is pending, and the
/// continuation of a superseded load returns without emitting, so nothing
/// of a previous source list (status, index, duration, error) is emitted
/// after a new load began.
///
/// **Positions** are read from the player and emitted every
/// [positionInterval] of wall time on the injected [Clock] while sound is
/// produced, plus once after each load and seek; equal values in a row are
/// not repeated. When a file ends by itself, just_audio's first report of the
/// next file on iOS still carries the old file's clock, which would place the
/// new file as far in as the old one lasted; until a correct report arrives
/// (milliseconds later) the position is counted here from the hand-over.
/// Durations are reported per file from the player's events
/// (the current file; just_audio prepares later files lazily) and again
/// when the player corrects them.
final class JustAudioBackend implements UpdatableAudioBackend {
  /// Creates the backend. Nothing is created on the platform until the
  /// first [load].
  ///
  /// [supportsBoost] defaults to "running on Android" and sets [maxVolume]
  /// (2.0 with boost, else 1.0). [createPlayer], [configureSession],
  /// [clock] and [fileExists] are seams for tests.
  JustAudioBackend({
    bool? supportsBoost,
    this._createPlayer,
    this._configureSession = configureSpokenAudioSession,
    this._clock = const SystemClock(),
    this._fileExists = _ioExists,
    this.positionInterval = const Duration(milliseconds: 200),
  }) : _boost = supportsBoost ?? _isAndroid;

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// The largest boost gain: about +6 dB through the loudness enhancer.
  static const double boostMaxVolume = 2.0;

  /// How often [positions] emits while sound is produced.
  final Duration positionInterval;

  final bool _boost;
  final AudioPlayerPortFactory? _createPlayer;
  final Future<void> Function() _configureSession;
  final Clock _clock;
  final LocalFileExists _fileExists;

  final _statuses = StreamController<BackendStatus>.broadcast(sync: true);
  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _indexes = StreamController<int>.broadcast(sync: true);
  final _durations = StreamController<FileDuration>.broadcast(sync: true);
  final _errors = StreamController<BackendError>.broadcast(sync: true);

  AudioPlayerPort? _player;
  StreamSubscription<PlayerEvent>? _events;
  Future<void>? _session;
  Timer? _ticker;

  List<String> _sources = const [];
  BackendStatus _status = BackendStatus.idle;
  int _index = 0;
  final Map<int, Duration> _known = {};
  Duration? _lastEmittedPosition;
  double _speed = 1.0;
  double _volume = 1.0;

  /// Bumped by every load (also a reload after a failure), [stop] and
  /// [dispose].
  int _generation = 0;

  /// The pending load, if any (player events are ignored meanwhile).
  Future<void>? _pendingLoad;

  /// Where a pending load opens, reported as the position meanwhile.
  Duration _pendingPosition = Duration.zero;

  /// Nesting depth of seeks in flight; events do not move the index then.
  int _seeking = 0;

  /// The file a seek moved to, until the player's events report it or
  /// [_expectedUntil] passes (so a player that never reports it, say because
  /// it already moved on, cannot freeze the index).
  int? _expectedIndex;
  DateTime _expectedUntil = DateTime(0);

  /// The clock ([PlaybackEvent.updateTime]) of the player's latest event.
  DateTime? _lastReport;

  /// Set while the current file was entered by a report that still carried
  /// the previous file's clock: that clock, and when the file was entered.
  ({DateTime report, DateTime enteredAt})? _staleHandOver;

  /// How long events naming another file than a seek's target are ignored.
  static const Duration staleIndexWindow = Duration(seconds: 1);

  /// Completed when the current generation ends, to release its awaits.
  Completer<void> _cancelled = Completer<void>();

  bool _disposed = false;
  Future<void>? _disposing;

  @override
  BackendStatus get status => _status;

  @override
  Stream<BackendStatus> get statuses => _statuses.stream;

  @override
  Duration get position {
    final player = _player;
    if (_sources.isEmpty || player == null) return Duration.zero;
    if (_pendingLoad != null) return _pendingPosition;
    return _clamp(_index, _positionInFile(player));
  }

  @override
  Stream<Duration> get positions => _positions.stream;

  @override
  int get currentIndex => _sources.isEmpty ? 0 : _index;

  @override
  Stream<int> get currentIndexes => _indexes.stream;

  @override
  Stream<FileDuration> get durations => _durations.stream;

  @override
  Stream<BackendError> get errors => _errors.stream;

  @override
  double get maxVolume => _boost ? boostMaxVolume : 1.0;

  // Commands.

  @override
  Future<void> load(
    List<BackendSource> sources, {
    int index = 0,
    Duration position = Duration.zero,
  }) async {
    _checkLive();
    if (sources.isEmpty) {
      throw ArgumentError.value(sources, 'sources', 'is empty');
    }
    if (index < 0 || index >= sources.length) {
      throw RangeError.index(index, sources, 'index');
    }
    await _open(
      [for (final s in sources) s.location],
      index,
      position.isNegative ? Duration.zero : position,
      fresh: true,
    );
  }

  /// Hands [paths] to the player, opening [index] at [position]. A [fresh]
  /// load forgets the durations of the previous list; a reload after a
  /// failure keeps them.
  Future<void> _open(
    List<String> paths,
    int index,
    Duration position, {
    required bool fresh,
  }) {
    final gen = _nextGeneration();
    _stopTicker();
    final player = _ensurePlayer();
    // The new list starts paused: drop the play intent of the previous one
    // now, so a play() issued after this call still counts.
    if (player.playing) unawaited(_quietly(player.pause));
    _expectedIndex = null;
    _staleHandOver = null;
    _sources = paths;
    _index = index;
    if (fresh) _known.clear();
    _pendingPosition = _clamp(index, position);
    _lastEmittedPosition = null;
    _setStatus(const BackendStatus(BackendPhase.loading));
    late final Future<void> done;
    done = _runOpen(gen, paths, index, _pendingPosition).whenComplete(() {
      if (identical(_pendingLoad, done)) _pendingLoad = null;
    });
    _pendingLoad = done;
    return done;
  }

  Future<void> _runOpen(
    int gen,
    List<String> paths,
    int index,
    Duration position,
  ) async {
    final cancelled = _cancelled.future;
    await Future.any([(_session ??= _configureSessionSafely()), cancelled]);
    if (gen != _generation) return;
    final player = _player!;
    Duration? first;
    BackendError? failure;
    try {
      // A superseded or stopped load may never finish on the platform; the
      // cancel signal still lets this future complete.
      first = await Future.any<Duration?>([
        player.setSources(
          paths,
          initialIndex: index,
          initialPosition: position,
        ),
        cancelled.then((_) => null),
      ]);
    } on PlayerInterruptedException catch (e) {
      failure = BackendError(
        BackendErrorKind.interrupted,
        fileIndex: index,
        message: e.message,
      );
    } on PlayerException catch (e) {
      failure = _mapError(e.code, e.message, e.index ?? index);
    } on Object catch (e) {
      failure = BackendError(
        BackendErrorKind.unknown,
        fileIndex: index,
        message: e.toString(),
      );
    }
    if (gen != _generation) return;
    if (failure != null) {
      _finishLoad(gen);
      _fail(failure, announceIndex: true);
      return;
    }
    _finishLoad(gen);
    final event = player.playbackEvent;
    final at = event.currentIndex ?? index;
    _index = at < paths.length ? at : index;
    _indexes.add(_index);
    final duration = first ?? event.duration;
    if (duration != null) _report(_index, duration);
    if (event.errorCode != null &&
        event.processingState == ProcessingState.idle) {
      _fail(_mapError(event.errorCode!, event.errorMessage, _index));
      return;
    }
    _setStatus(_statusFrom(event.processingState, player.playing));
    _emitPosition();
    _syncTicker();
  }

  /// Starts a generation, releasing whatever the previous one awaits.
  int _nextGeneration() {
    if (!_cancelled.isCompleted) _cancelled.complete();
    _cancelled = Completer<void>();
    return ++_generation;
  }

  void _finishLoad(int gen) {
    if (gen == _generation) _pendingLoad = null;
  }

  /// Grows or relocates the loaded list while it plays (a book still
  /// downloading, then handed to the library).
  ///
  /// What the listener hears: files after the old end are appended with
  /// just_audio's `addAudioSources`, so playing on from the old last file
  /// hands over to them like inside one playlist. A file that is not the
  /// current one and has a new location is swapped (removed and inserted at
  /// the same index); the current file keeps playing from the location it
  /// was opened from (its decoder holds the file), and the new location is
  /// used the next time it is opened. Nothing seeks, pauses or restarts.
  /// While a swap runs the position and the play intent are the player's own.
  @override
  Future<void> updateSources(List<BackendSource> sources) async {
    _checkLive();
    _checkLoaded();
    if (sources.length < _sources.length) {
      throw ArgumentError.value(sources, 'sources', 'shorter than the list');
    }
    final pending = _pendingLoad;
    if (pending != null) {
      final gen = _generation;
      await pending;
      if (gen != _generation || _disposed) return;
    }
    final gen = _generation;
    final player = _player!;
    final paths = [for (final s in sources) s.location];
    final old = _sources;
    try {
      for (var i = 0; i < old.length; i++) {
        if (i == _index || old[i] == paths[i]) continue;
        await player.replaceSourceAt(i, paths[i]);
        if (gen != _generation || _disposed) return;
      }
      if (paths.length > old.length) {
        await player.addSources(paths.sublist(old.length));
        if (gen != _generation || _disposed) return;
      }
    } on Object catch (e) {
      if (gen != _generation || _disposed) return;
      _sources = paths;
      _fail(
        BackendError(
          BackendErrorKind.unknown,
          fileIndex: _index,
          message: e.toString(),
        ),
      );
      return;
    }
    _sources = paths;
  }

  @override
  Future<void> play() async {
    _checkLive();
    _checkLoaded();
    final phase = _status.phase;
    if (phase == BackendPhase.completed || phase == BackendPhase.failed) return;
    if (_status.playing) return;
    _player!.play();
    _setStatus(BackendStatus(phase, playing: true));
    _syncTicker();
  }

  @override
  Future<void> pause() async {
    _checkLive();
    final player = _player;
    if (_sources.isEmpty || player == null || !_status.playing) return;
    _setStatus(BackendStatus(_status.phase));
    _syncTicker();
    await _quietly(player.pause);
    // Hold the position where the pause landed.
    _emitPosition();
  }

  @override
  Future<void> seek(int index, Duration position) async {
    _checkLive();
    _checkLoaded();
    if (index < 0 || index >= _sources.length) {
      throw RangeError.index(index, _sources, 'index');
    }
    final pending = _pendingLoad;
    if (pending != null) {
      final gen = _generation;
      await pending;
      if (gen != _generation || _disposed) return;
    }
    final target = _clamp(
      index,
      position.isNegative ? Duration.zero : position,
    );
    final player = _player!;
    if (_status.phase == BackendPhase.failed ||
        player.playbackEvent.processingState == ProcessingState.idle) {
      // A failed player cannot seek (just_audio ignores a seek while idle):
      // open the same list again at the target. It starts paused.
      await _open(_sources, index, target, fresh: false);
      return;
    }
    final gen = _generation;
    _staleHandOver = null;
    final wasCompleted = _status.phase == BackendPhase.completed;
    _seeking++;
    try {
      await player.seek(target, index: index);
    } on Object catch (e) {
      if (gen != _generation || _disposed) return;
      _fail(
        BackendError(
          BackendErrorKind.unknown,
          fileIndex: index,
          message: e.toString(),
        ),
      );
      return;
    } finally {
      _seeking--;
    }
    if (gen != _generation || _disposed) return;
    if (_index != index) {
      _index = index;
      _indexes.add(index);
    }
    // Until the player reports the target file, its events may still carry
    // the old one; do not let them move the index back.
    _expectedIndex = index;
    _expectedUntil = _clock.now().add(staleIndexWindow);
    if (wasCompleted && _status.phase == BackendPhase.completed) {
      // Left the end: ready, paused (the player was paused at the end).
      _setStatus(const BackendStatus(BackendPhase.ready));
    }
    _onPlayerEvent();
    _lastEmittedPosition = null;
    _emitPosition();
  }

  @override
  Future<void> setSpeed(double speed) async {
    _checkLive();
    if (!(speed > 0) || speed.isInfinite) {
      throw ArgumentError.value(speed, 'speed', 'must be greater than zero');
    }
    _speed = speed;
    final player = _player;
    if (player != null) await _quietly(() => player.setSpeed(speed));
  }

  @override
  Future<void> setVolume(double volume) async {
    _checkLive();
    if (volume.isNaN || volume < 0 || volume > maxVolume) {
      throw ArgumentError.value(volume, 'volume', 'must be 0 to $maxVolume');
    }
    _volume = volume;
    final player = _player;
    if (player != null) await _applyVolume(player);
  }

  Future<void> _applyVolume(AudioPlayerPort player) async {
    final v = _volume;
    await _quietly(() => player.setVolume(v > 1.0 ? 1.0 : v));
    if (player.supportsBoost) {
      await _quietly(() => player.setBoostGain(boostDecibels(v)));
    }
  }

  @override
  Future<void> stop() async {
    _checkLive();
    if (_sources.isEmpty && _status.phase == BackendPhase.idle) return;
    _nextGeneration();
    _pendingLoad = null;
    _sources = const [];
    _index = 0;
    _known.clear();
    _lastEmittedPosition = null;
    _stopTicker();
    _setStatus(BackendStatus.idle);
    final player = _player;
    if (player != null) await _quietly(player.stop);
  }

  @override
  Future<void> dispose() => _disposing ??= _runDispose();

  Future<void> _runDispose() async {
    _disposed = true;
    _nextGeneration();
    _pendingLoad = null;
    _stopTicker();
    await _events?.cancel();
    final player = _player;
    _player = null;
    if (player != null) await _quietly(player.dispose);
    await Future.wait([
      _statuses.close(),
      _positions.close(),
      _indexes.close(),
      _durations.close(),
      _errors.close(),
    ]);
  }

  // Player.

  AudioPlayerPort _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final create = _createPlayer ?? () => JustAudioPlayerPort(android: _boost);
    final player = _player = create();
    _events = player.playerEventStream.listen(
      (_) => _onPlayerEvent(),
      onError: (Object _) {
        // Errors also arrive as the error code of a playback event.
      },
    );
    if (_speed != 1.0) unawaited(_quietly(() => player.setSpeed(_speed)));
    if (_volume != 1.0) unawaited(_applyVolume(player));
    return player;
  }

  Future<void> _configureSessionSafely() async {
    try {
      await _configureSession().timeout(const Duration(seconds: 3));
    } on Object catch (e) {
      // Playback still works with the platform's default session.
      debugPrint('Golpo: audio session setup failed: $e');
    }
  }

  /// The player's position, or the time since the hand-over while its report
  /// still counts from the previous file's clock.
  Duration _positionInFile(AudioPlayerPort player) {
    final stale = _staleHandOver;
    if (stale == null || player.playbackEvent.updateTime != stale.report) {
      return player.position;
    }
    return _status.isSounding
        ? _clock.now().difference(stale.enteredAt) * _speed
        : Duration.zero;
  }

  /// Reconciles from the player's current values (the event that triggered
  /// this may be stale).
  void _onPlayerEvent() {
    final player = _player;
    if (_disposed || player == null || _sources.isEmpty) return;
    final event = player.playbackEvent;
    final lastReport = _lastReport;
    _lastReport = event.updateTime;
    if (_pendingLoad != null) return;
    final state = event.processingState;
    if (event.errorCode != null && state == ProcessingState.idle) {
      if (_status.phase != BackendPhase.failed) {
        _fail(
          _mapError(
            event.errorCode!,
            event.errorMessage,
            event.currentIndex ?? _index,
          ),
        );
      }
      return;
    }
    if (_status.phase == BackendPhase.failed) return;
    final at = event.currentIndex;
    if (_expectedIndex != null &&
        (at == _expectedIndex || _clock.now().isAfter(_expectedUntil))) {
      _expectedIndex = null;
    }
    if (_seeking == 0 &&
        _expectedIndex == null &&
        at != null &&
        at != _index &&
        at < _sources.length) {
      _staleHandOver =
          lastReport != null && !event.updateTime.isAfter(lastReport)
          ? (report: event.updateTime, enteredAt: _clock.now())
          : null;
      _index = at;
      _indexes.add(at);
      _lastEmittedPosition = null;
    }
    final duration = event.duration;
    if (at != null && at == _index && duration != null) _report(at, duration);
    if (state == ProcessingState.idle) return;
    final next = _statusFrom(state, player.playing);
    if (next.phase == BackendPhase.completed && player.playing) {
      // just_audio keeps playing true at the end; a later seek would start
      // sound by itself. The contract wants `completed` then paused.
      unawaited(_quietly(player.pause));
    }
    _setStatus(next);
    _syncTicker();
  }

  static BackendStatus _statusFrom(ProcessingState state, bool playing) {
    final phase = switch (state) {
      ProcessingState.idle || ProcessingState.loading => BackendPhase.loading,
      ProcessingState.buffering => BackendPhase.buffering,
      ProcessingState.ready => BackendPhase.ready,
      ProcessingState.completed => BackendPhase.completed,
    };
    return BackendStatus(
      phase,
      playing: playing && phase != BackendPhase.completed,
    );
  }

  /// Maps a player error [code] for the file at [index] to a typed error.
  BackendError _mapError(int code, String? message, int index) {
    final valid = index >= 0 && index < _sources.length;
    final file = valid ? index : _index;
    final location = file < _sources.length ? _sources[file] : null;
    final linked = location != null && _isLinked(location);
    final BackendErrorKind kind;
    if (code == justAudioAbortCode) {
      kind = BackendErrorKind.interrupted;
    } else if (location == null) {
      kind = BackendErrorKind.unknown;
    } else {
      final path = localPathOf(location);
      // A linked document that fails to load lost its grant or its file
      // (add-library design L6): it reports the book missing.
      kind = path == null
          ? (linked ? BackendErrorKind.fileMissing : BackendErrorKind.unknown)
          : (_fileExists(path)
                ? BackendErrorKind.decode
                : BackendErrorKind.fileMissing);
    }
    return BackendError(
      kind,
      fileIndex: file,
      // The system's words for a linked file hold its name.
      message: linked ? '($code)' : '($code) $message',
    );
  }

  /// Whether [location] is the address of a linked document: `content:` on
  /// Android, `bookmark:` on iOS (add-library design L6, L11).
  static bool _isLinked(String location) =>
      const {'content', 'bookmark'}.contains(Uri.tryParse(location)?.scheme);

  /// The local path of [location], or null for a remote URI.
  static String? localPathOf(String location) {
    final uri = Uri.tryParse(location);
    if (uri == null || !uri.hasScheme) return location;
    if (uri.scheme == 'file') return uri.toFilePath();
    // A Windows drive letter parses as a scheme; anything longer is remote.
    return uri.scheme.length == 1 ? location : null;
  }

  /// Enters `failed` with [error]. [announceIndex] emits the index even
  /// when unchanged (a load that ends in a failure still "finishes").
  void _fail(BackendError error, {bool announceIndex = false}) {
    final player = _player;
    final at = error.fileIndex;
    final moved = at != null && at != _index && at < _sources.length;
    if (moved) _index = at;
    if (moved || announceIndex) _indexes.add(_index);
    _expectedIndex = null;
    _stopTicker();
    _errors.add(error);
    _setStatus(const BackendStatus(BackendPhase.failed));
    if (player != null && player.playing) unawaited(_quietly(player.pause));
  }

  void _report(int index, Duration duration) {
    if (duration <= Duration.zero || _known[index] == duration) return;
    _known[index] = duration;
    _durations.add(FileDuration(index, duration));
  }

  Duration _clamp(int index, Duration position) {
    if (position.isNegative) return Duration.zero;
    final known = _known[index];
    return known != null && position > known ? known : position;
  }

  void _setStatus(BackendStatus next) {
    if (_disposed || next == _status) return;
    _status = next;
    _statuses.add(next);
  }

  void _emitPosition() {
    if (_disposed || _sources.isEmpty) return;
    final p = position;
    if (p == _lastEmittedPosition) return;
    _lastEmittedPosition = p;
    _positions.add(p);
  }

  void _syncTicker() {
    if (_status.isSounding && !_disposed) {
      _ticker ??= _clock.scheduleRepeating(positionInterval, _emitPosition);
    } else {
      _stopTicker();
    }
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  void _checkLive() {
    if (_disposed) throw StateError('The audio backend was disposed.');
  }

  void _checkLoaded() {
    if (_sources.isEmpty) throw StateError('Nothing is loaded.');
  }

  /// Runs a platform call whose failure must not escape: media failures
  /// arrive as player events instead.
  static Future<void> _quietly(Future<void> Function() call) async {
    try {
      await call();
    } on Object catch (e) {
      debugPrint('Golpo: audio player call failed: $e');
    }
  }
}
