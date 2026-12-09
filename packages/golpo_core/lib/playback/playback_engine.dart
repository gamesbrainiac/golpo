/// The playback state machine: one book at a time on one [AudioBackend].
library;

import 'dart:async';
import 'dart:collection';

import 'audio_backend.dart';
import 'book_source.dart';
import 'book_timeline.dart';
import 'clock.dart';
import 'playback_capabilities.dart';
import 'playback_settings_store.dart';
import 'playback_speed.dart';
import 'playback_state.dart';
import 'playback_store.dart';
import 'smart_rewind_policy.dart';

/// Plays books through an [AudioBackend], keeping one book-wide position.
///
/// **Commands** ([load], [play], [pause], [seek]) are serialised on one
/// queue: each runs to completion before the next starts, so backend calls
/// never interleave. Their futures complete when the command has taken
/// effect, was skipped, or failed; they never throw. Failures move the state
/// to [PlaybackStatus.error] instead. Ordering rules (last intent wins):
///
/// - [load] supersedes everything requested before it: a load still running
///   stops at its next step, and queued commands of the previous book are
///   dropped. Commands requested after a load wait for it and apply to the
///   new book (so `play` during `load` plays the new book).
/// - A queued [seek] directly followed by another [seek] is skipped; the
///   reported position jumps to the newest target at once.
/// - [pause] and [play] queued behind a seek run after it, from its target.
/// - [nextChapter], [previousChapter] and [seekToChapter] are queued like
///   [seek] but resolve their target when they run, from the position the
///   earlier commands left. So every press counts (three quick
///   [nextChapter] calls move three chapters on) and, unlike back-to-back
///   seeks, none of them is skipped. They keep the play state and save the
///   position like a seek does.
///
/// **Position** is always derived from the backend's file index and offset
/// through the book's [BookTimeline]; backend events are only triggers and
/// their payloads are not trusted, so a late tick cannot reinstate an old
/// position. While a seek is requested or in flight the reported position is
/// its target. Ticks never move the position backwards; only [seek], [load]
/// and a duration correction (which keeps the audio where it is but may
/// shift the book position of later files) can. Backend events are ignored
/// while a command runs (each command reconciles from the backend when it
/// ends) and when they belong to a book that is no longer current
/// (generation check).
///
/// **Persistence** at this stage: the position is written through
/// [PlaybackStore] when playback stops (pause, end of book, error), after a
/// seek, every [saveInterval] of played audio while playing (a [Clock]
/// timer), and flushed on pause, before another book is loaded and on
/// [dispose]. Writes run one at a time and consecutive position writes of a
/// book are coalesced. Store failures are swallowed: losing a position write
/// must not stop playback.
///
/// **Speed**: [setSpeed] and [setDefaultSpeed] are commands on the same
/// queue (see their docs for the per-book and global rules). The effective
/// speed of a loaded book is its saved speed, else the global default.
///
/// **Volume boost** ([setVolumeBoost]) is a global setting, off by default,
/// offered only where [capabilities] say so. When on it sets the backend
/// volume to [volumeBoostGain] (capped at the backend's `maxVolume`); on
/// platforms without boost the engine never calls `setVolume` and reports
/// [volumeBoostAvailable] false. It is applied on [load] and when changed and
/// never touches position or speed.
///
/// **Smart rewind** ([smartRewind], [setSmartRewind]): the engine remembers
/// when playback last paused (wall time from the [Clock]; the time is also
/// written with `PlaybackStore.recordPause` and read back on [load], so it
/// survives a restart). The first [play] after a pause or load seeks back by
/// the policy's amount (never before the start of the book; chapters and
/// files are crossed freely) and then starts, in the same command, so
/// nothing audible plays before the jump. It applies once. Any [seek] or
/// chapter jump that runs while paused cancels the pending rewind: the user
/// chose where to resume.
///
/// Extension points for later tasks: add a command as a method that enqueues
/// a body with [PlaybackState] fields to extend; skip and chapter navigation
/// can be expressed as seeks.
final class PlaybackEngine {
  /// Creates an engine. Nothing happens until [load].
  ///
  /// The global default speed (used by books without their own speed) is
  /// read from [settings] at the first [load]. Without [settings] it lives in
  /// memory and starts at [defaultSpeed].
  PlaybackEngine({
    required this._backend,
    required this._store,
    required this._source,
    required this._clock,
    PlaybackSettingsStore? settings,
    this.capabilities = const PlaybackCapabilities(),
    double defaultSpeed = 1.0,
    this.saveInterval = const Duration(seconds: 5),
  }) : _defaultSpeed = PlaybackSpeed.of(defaultSpeed),
       _defaultKnown = settings == null,
       _boostKnown = settings == null,
       _rewindKnown = settings == null,
       _settings =
           settings ??
           InMemoryPlaybackSettingsStore(PlaybackSpeed.of(defaultSpeed)),
       _writer = _StoreWriter(_store) {
    _subscriptions = [
      _backend.statuses.listen((_) => _onBackendChange()),
      _backend.positions.listen((_) => _onBackendChange()),
      _backend.currentIndexes.listen((_) => _onBackendChange()),
      _backend.durations.listen(_onDuration),
      _backend.errors.listen(_onError),
    ];
  }

  /// "Previous chapter" restarts the current chapter only when more than this
  /// far into it; at or below it goes to the preceding chapter.
  static const Duration previousChapterThreshold = Duration(seconds: 3);

  /// Speed used for books without their own: the global default as last
  /// read or set. Before the first [load] with a settings store it is the
  /// constructor's value.
  double get defaultSpeed => _defaultSpeed.value;

  /// The backend volume while boost is on (before the cap at the backend's
  /// `maxVolume`). The spec names no levels: boost is on or off.
  static const double volumeBoostGain = 2.0;

  /// What the platform supports.
  final PlaybackCapabilities capabilities;

  /// Whether the volume boost setting exists on this platform; false means
  /// the UI hides it.
  bool get volumeBoostAvailable => capabilities.supportsVolumeBoost;

  /// Whether boost is on. Always false where it is unavailable, whatever the
  /// stored value.
  bool get volumeBoost => volumeBoostAvailable && _boost;

  /// The smart rewind policy in effect.
  SmartRewindPolicy get smartRewind => _rewind;

  /// At most this much audio is played between periodic position saves.
  final Duration saveInterval;

  final AudioBackend _backend;
  final PlaybackStore _store;
  final BookSource _source;
  final Clock _clock;
  final PlaybackSettingsStore _settings;
  PlaybackSpeed _defaultSpeed;

  /// Whether [_defaultSpeed] is the settings' value (read or set) and not
  /// just the constructor's placeholder.
  bool _defaultKnown;

  bool _boost = false;
  bool _boostKnown;
  SmartRewindPolicy _rewind = SmartRewindPolicy.standard();
  bool _rewindKnown;

  /// The volume last handed to the backend by the engine.
  double _appliedVolume = 1.0;

  /// Serialises settings writes; failures are swallowed like store writes.
  Future<void> _settingsWrites = Future.value();
  final _StoreWriter _writer;
  late final List<StreamSubscription<Object?>> _subscriptions;
  final _states = StreamController<PlaybackState>.broadcast();

  PlaybackState _state = PlaybackState.initial;

  final _queue = ListQueue<_Command>();
  _Command? _current;

  /// Bumped by every [load] request and by [dispose]. Commands, async
  /// continuations and timers carry the generation they were made in and do
  /// nothing once it is no longer current.
  int _generation = 0;

  /// The generation whose source list was last handed to the backend.
  int _backendGeneration = -1;

  _ActiveBook? _active;
  final List<FileDuration> _pendingDurations = [];
  BackendError? _lastError;
  bool _timelineChanged = false;

  Duration? _seekTarget;
  bool _seekInFlight = false;

  Timer? _saveTimer;
  bool _disposed = false;
  Future<void>? _disposing;

  /// The current state.
  PlaybackState get state => _state;

  /// Emits every change of [state] (asynchronously, without replay). Closes
  /// on [dispose].
  Stream<PlaybackState> get states => _states.stream;

  /// Opens [bookId], restores its saved position and speed and prepares the
  /// backend paused ([PlaybackStatus.ready]). The current book, if any, is
  /// paused and its position saved first. Supersedes earlier commands.
  Future<void> load(String bookId) {
    if (_disposed) return Future.value();
    final gen = ++_generation;
    return _enqueue(_Kind.load, gen, () => _runLoad(bookId, gen));
  }

  /// Starts or resumes playback from the current position. A no-op without a
  /// loaded book, when already playing, and in `completed` or `error` (replay
  /// and retry belong to later tasks).
  Future<void> play() => _command(_Kind.play, _runPlay);

  /// Pauses, keeping the position, and saves it. A no-op without a book.
  Future<void> pause() => _command(_Kind.pause, _runPause);

  /// Moves to [position] on the book timeline, clamped to `[0, total]`. The
  /// play state is kept; from `completed` or `error` the engine becomes
  /// `paused` (or `error` again when the target file fails).
  Future<void> seek(Duration position) {
    if (_disposed) return Future.value();
    final gen = _generation;
    final a = _activeFor(gen);
    if (a != null) {
      // Report the target at once so a scrubber never snaps back.
      _showSeekTarget(a, position);
    }
    return _enqueue(_Kind.seek, gen, () => _runSeek(position, gen));
  }

  /// Moves to the start of the next chapter. A no-op in the last chapter and
  /// in a book without chapters. The play state is kept.
  Future<void> nextChapter() => _chapterCommand(_ChapterJump.next);

  /// Moves to the previous chapter, or restarts the current one.
  ///
  /// When the position is at most [previousChapterThreshold] (3 seconds,
  /// inclusive: exactly 3.000 s still goes back) into the current chapter,
  /// the target is the start of the preceding chapter; further in, it is the
  /// start of the current chapter. The spec words the restart case as "more
  /// than 3 seconds", so the boundary itself belongs to the previous-chapter
  /// case. The distance is measured in audio position (not wall time, so
  /// speed does not matter). In the first chapter the target is always the
  /// start of the book. A no-op in a book without chapters. The play state
  /// is kept.
  Future<void> previousChapter() => _chapterCommand(_ChapterJump.previous);

  /// Moves to the start of chapter [index] (zero-based, as in
  /// `PlaybackState.timeline.chapters`). An index outside the chapters is
  /// ignored. The play state is kept.
  Future<void> seekToChapter(int index) =>
      _chapterCommand(_ChapterJump.toIndex, index);

  /// Sets the speed of the current book (and, once loaded, of a book being
  /// loaded) to [speed], snapped to 0.05 and clamped to 0.5..4.0 (see
  /// [PlaybackSpeed.of]).
  ///
  /// The speed is the book's own: it is saved in the [PlaybackStore], takes
  /// precedence over the global default from then on, and does not change
  /// the global default. Works playing and paused and never moves the
  /// position. The periodic save timer is restarted, since its period
  /// depends on the speed. A no-op without a book; a later [load]
  /// supersedes a queued one like any command.
  Future<void> setSpeed(double speed) {
    final next = PlaybackSpeed.of(speed);
    return _command(_Kind.speed, (gen) => _runSetSpeed(next, gen));
  }

  /// Sets the global default speed to [speed] (snapped and clamped like
  /// [setSpeed]) and saves it in the settings store.
  ///
  /// Books without their own speed use it, the loaded one at once. A book
  /// speed set with [setSpeed] is not changed. Works without a book. The
  /// value is taken at once (also by a [load] queued later) and is not
  /// dropped by a later [load]; only applying it to the current book is
  /// queued.
  Future<void> setDefaultSpeed(double speed) {
    if (_disposed) return Future.value();
    final next = PlaybackSpeed.of(speed);
    _defaultSpeed = next;
    _defaultKnown = true;
    final write = _settingsWrites.then((_) async {
      try {
        await _settings.setDefaultSpeed(next);
      } on Object {
        // The value stays in effect for this session; a later set retries.
      }
    });
    _settingsWrites = write;
    final applied = _command(_Kind.speed, _runDefaultSpeed);
    return Future.wait([write, applied]).then((_) {});
  }

  /// Turns volume boost on or off (global, saved in the settings store).
  /// Ignored where [volumeBoostAvailable] is false: nothing is applied or
  /// saved. The value is taken at once; applying it to the backend is queued
  /// and never changes position or speed.
  Future<void> setVolumeBoost({required bool on}) {
    if (_disposed || !volumeBoostAvailable) return Future.value();
    _boost = on;
    _boostKnown = true;
    final write = _writeSetting(() => _settings.setVolumeBoost(on: on));
    final applied = _command(_Kind.volume, (gen) => _applyVolume());
    return Future.wait([write, applied]).then((_) {});
  }

  /// Replaces the smart rewind policy (use [SmartRewindPolicy.withEnabled]
  /// to switch it off) and saves it. Takes effect at once, also for a pause
  /// that is already running.
  Future<void> setSmartRewind(SmartRewindPolicy policy) {
    if (_disposed) return Future.value();
    _rewind = policy;
    _rewindKnown = true;
    return _writeSetting(() => _settings.setSmartRewind(policy));
  }

  Future<void> _writeSetting(Future<void> Function() write) {
    final done = _settingsWrites.then((_) async {
      try {
        await write();
      } on Object {
        // The value stays in effect for this session; a later set retries.
      }
    });
    _settingsWrites = done;
    return done;
  }

  /// Pauses the backend, saves and flushes the position and closes [states].
  /// Queued commands are dropped and a running one stops at its next step.
  /// Idempotent; afterwards commands are no-ops and nothing is emitted. The
  /// backend itself is left to its owner.
  Future<void> dispose() => _disposing ??= _runDispose();

  // Queue.

  Future<void> _command(_Kind kind, Future<void> Function(int gen) body) {
    if (_disposed) return Future.value();
    final gen = _generation;
    return _enqueue(kind, gen, () => body(gen));
  }

  Future<void> _chapterCommand(_ChapterJump jump, [int index = 0]) {
    if (_disposed) return Future.value();
    final gen = _generation;
    return _enqueue(_Kind.chapter, gen, () => _runChapter(jump, index, gen));
  }

  Future<void> _enqueue(_Kind kind, int gen, Future<void> Function() body) {
    final command = _Command(kind, gen, body);
    _queue.add(command);
    if (_current == null) unawaited(_pump());
    return command.done.future;
  }

  /// Runs queued commands one at a time. The first runs synchronously up to
  /// its first await, so a command issued while idle takes effect at once.
  Future<void> _pump() async {
    while (_queue.isNotEmpty) {
      final command = _queue.removeFirst();
      _current = command;
      try {
        if (_shouldRun(command)) await command.body();
      } on Object catch (e) {
        if (!_disposed && command.generation == _generation) {
          _fail(PlaybackErrorKind.unknown, message: e.toString());
        }
      } finally {
        _current = null;
        command.done.complete();
      }
    }
  }

  bool _shouldRun(_Command command) {
    if (_disposed || command.generation != _generation) return false;
    if (command.kind == _Kind.seek && _queue.isNotEmpty) {
      final next = _queue.first;
      if (next.kind == _Kind.seek && next.generation == command.generation) {
        return false;
      }
    }
    return true;
  }

  /// The loaded book when [gen] is still current, else null.
  _ActiveBook? _activeFor(int gen) {
    final a = _active;
    if (_disposed || gen != _generation || a == null) return null;
    return a.generation == gen ? a : null;
  }

  bool get _seekPending =>
      _seekInFlight ||
      _queue.any((c) => c.kind == _Kind.seek && c.generation == _generation);

  // Commands.

  Future<void> _runLoad(String bookId, int gen) async {
    await _leaveActive();
    if (gen != _generation) return;
    _seekTarget = null;
    _lastError = null;
    _pendingDurations.clear();
    _setState(
      PlaybackState(
        status: PlaybackStatus.loading,
        bookId: bookId,
        speed: _state.speed,
      ),
    );

    final PlayableBook book;
    final SavedPlayback? saved;
    try {
      book = await _source.open(bookId);
      if (gen != _generation) return;
      saved = await _store.load(bookId);
    } on BookSourceException catch (e) {
      if (gen != _generation) return;
      await _unloadBackend();
      if (gen != _generation) return;
      _fail(
        switch (e.failure) {
          BookSourceFailure.unknownBook => PlaybackErrorKind.unknownBook,
          BookSourceFailure.noFiles => PlaybackErrorKind.noFiles,
          BookSourceFailure.missingFiles => PlaybackErrorKind.missingFiles,
        },
        fileIndex: e.missingIndexes.isEmpty ? null : e.missingIndexes.first,
        message: e.toString(),
      );
      return;
    }
    if (gen != _generation) return;
    if (saved == null) {
      await _unloadBackend();
      if (gen != _generation) return;
      _fail(PlaybackErrorKind.unknownBook, message: 'Not in the store.');
      return;
    }

    var timeline = BookTimeline.fromBook(book);
    await _readSettings();
    if (gen != _generation) return;
    final ownSpeed = saved.speed == null
        ? null
        : PlaybackSpeed.of(saved.speed!);
    final speed = (ownSpeed ?? _defaultSpeed).value;
    final start = timeline.clampPosition(
      Duration(milliseconds: saved.positionMs),
    );
    final at = timeline.toFilePosition(start);
    await _backend.setSpeed(speed);
    if (gen != _generation) return;
    await _applyVolume();
    if (gen != _generation) return;
    // Duration reports from here on belong to this book (see _onDuration).
    _backendGeneration = gen;
    await _backend.load(
      [for (final f in book.files) BackendSource(f.location)],
      index: at.index,
      position: at.offset,
    );
    if (gen != _generation) return;
    for (final d in _pendingDurations) {
      timeline = timeline.withCorrectedDuration(d.index, d.duration);
    }
    _pendingDurations.clear();
    _active = _ActiveBook(bookId, book, timeline, gen)
      ..ownSpeed = ownSpeed
      ..pausedAt = saved.lastPauseAt
      ..rewindPending = saved.lastPauseAt != null;
    _setState(
      PlaybackState(
        status: PlaybackStatus.loading,
        bookId: bookId,
        book: book,
        timeline: timeline,
        position: timeline.clampPosition(start),
        fileIndex: at.index,
        speed: speed,
      ),
    );
    _reconcile(allowBackwards: true);
  }

  /// Reads the global settings once each; a failed read keeps the
  /// placeholder and is retried by the next load. A set during a read wins.
  Future<void> _readSettings() async {
    if (!_defaultKnown) {
      try {
        final read = await _settings.defaultSpeed();
        if (!_defaultKnown) {
          _defaultSpeed = read;
          _defaultKnown = true;
        }
      } on Object {
        // Keep the placeholder.
      }
    }
    if (!_boostKnown && volumeBoostAvailable) {
      try {
        final read = await _settings.volumeBoost();
        if (!_boostKnown) {
          _boost = read;
          _boostKnown = true;
        }
      } on Object {
        // Keep boost off.
      }
    }
    if (!_rewindKnown) {
      try {
        final read = await _settings.smartRewind();
        if (!_rewindKnown) {
          _rewind = read;
          _rewindKnown = true;
        }
      } on Object {
        // Keep the standard table.
      }
    }
  }

  /// Hands the boost gain to the backend when it differs from what was last
  /// handed over. Never called on platforms without boost.
  Future<void> _applyVolume() async {
    if (!volumeBoostAvailable) return;
    final target = volumeBoost
        ? (volumeBoostGain < _backend.maxVolume
              ? volumeBoostGain
              : _backend.maxVolume)
        : 1.0;
    if (target == _appliedVolume) return;
    await _backend.setVolume(target);
    _appliedVolume = target;
  }

  Future<void> _runSetSpeed(PlaybackSpeed speed, int gen) async {
    final a = _activeFor(gen);
    if (a == null) return;
    a.ownSpeed = speed;
    _writer.setSpeed(a.bookId, speed.value);
    await _applySpeed(a, speed, gen);
  }

  Future<void> _runDefaultSpeed(int gen) async {
    final a = _activeFor(gen);
    if (a == null || a.ownSpeed != null) return;
    await _applySpeed(a, _defaultSpeed, gen);
  }

  /// Hands [speed] to the backend and the state, then restarts the save
  /// timer for the new period.
  Future<void> _applySpeed(_ActiveBook a, PlaybackSpeed speed, int gen) async {
    if (_backend.status.phase != BackendPhase.idle) {
      await _backend.setSpeed(speed.value);
      if (_activeFor(gen) == null) return;
    }
    _reconcile();
    _setState(_state.copyWith(speed: speed.value, error: _state.error));
    if (_state.isPlaying) _restartSaveTimer();
  }

  Future<void> _runPlay(int gen) async {
    final a = _activeFor(gen);
    if (a == null) return;
    final status = _state.status;
    if (status == PlaybackStatus.error || status == PlaybackStatus.completed) {
      return;
    }
    if (!_backend.status.playing) {
      await _applySmartRewind(a, gen);
      if (_activeFor(gen) == null) return;
      await _backend.play();
      if (_activeFor(gen) == null) return;
    }
    _reconcile();
    if (_state.isPlaying) _writer.recordPlayed(a.bookId);
  }

  /// Seeks back by the policy's amount for the time since the last pause,
  /// once per pause (or load). The caller starts the sound afterwards.
  Future<void> _applySmartRewind(_ActiveBook a, int gen) async {
    if (!a.rewindPending) return;
    a.rewindPending = false;
    final pausedAt = a.pausedAt;
    if (pausedAt == null) return;
    final amount = _rewind.rewindFor(_clock.now().difference(pausedAt));
    if (amount <= Duration.zero) return;
    final position = _backend.status.phase == BackendPhase.idle
        ? _state.position
        : a.timeline.fromFilePosition(_backend.currentIndex, _backend.position);
    if (position <= Duration.zero) return;
    final target = position - amount;
    await _moveTo(
      a,
      target.isNegative ? Duration.zero : target,
      gen,
      rewind: true,
    );
  }

  Future<void> _runPause(int gen) async {
    if (_activeFor(gen) == null) return;
    if (_backend.status.playing) {
      await _backend.pause();
      if (_activeFor(gen) == null) return;
    }
    _reconcile();
    _savePosition();
    unawaited(_writer.flush());
  }

  Future<void> _runChapter(_ChapterJump jump, int index, int gen) async {
    final a = _activeFor(gen);
    if (a == null) return;
    final timeline = a.timeline;
    final chapters = timeline.chapters;
    if (chapters.isEmpty) return;
    // Where the audio is now: earlier commands have finished, so the backend
    // is the truth (the displayed position may already show a later seek).
    final position = _backend.status.phase == BackendPhase.idle
        ? _state.position
        : timeline.fromFilePosition(_backend.currentIndex, _backend.position);
    final current = timeline.chapterIndexAt(position)!;
    final int target;
    switch (jump) {
      case _ChapterJump.next:
        if (current + 1 >= chapters.length) return;
        target = current + 1;
      case _ChapterJump.previous:
        final inChapter = timeline.positionInChapter(position);
        target = inChapter <= previousChapterThreshold && current > 0
            ? current - 1
            : current;
      case _ChapterJump.toIndex:
        if (index < 0 || index >= chapters.length) return;
        target = index;
    }
    await _moveTo(a, chapters[target].start, gen);
  }

  Future<void> _runSeek(Duration requested, int gen) async {
    final a = _activeFor(gen);
    if (a == null) return;
    await _moveTo(a, requested, gen);
  }

  /// Seeks the backend. A user move (anything but the smart [rewind]) made
  /// while paused cancels the pending smart rewind.
  Future<void> _moveTo(
    _ActiveBook a,
    Duration requested,
    int gen, {
    bool rewind = false,
  }) async {
    if (!rewind && !_backend.status.playing) a.rewindPending = false;
    final target = a.timeline.clampPosition(requested);
    final at = a.timeline.toFilePosition(target);
    _showSeekTarget(a, target);
    _seekInFlight = true;
    try {
      await _backend.seek(at.index, at.offset);
    } finally {
      _seekInFlight = false;
    }
    if (_activeFor(gen) == null) return;
    _reconcile(allowBackwards: true);
    if (!_seekPending) _savePosition();
  }

  Future<void> _runDispose() async {
    _disposed = true;
    _generation++;
    final dropped = [..._queue];
    _queue.clear();
    for (final c in dropped) {
      c.done.complete();
    }
    final running = _current;
    if (running != null) await running.done.future;
    _cancelSaveTimer();
    await _settingsWrites;
    try {
      await _leaveActive();
    } on Object {
      // The owner may have disposed the backend first; nothing to pause.
    }
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await _states.close();
  }

  /// Pauses the loaded book, saves its position under its own id and flushes
  /// the store. Afterwards no book is active, so its events are ignored.
  Future<void> _leaveActive() async {
    final a = _active;
    if (a == null) return;
    _active = null;
    _cancelSaveTimer();
    var wasPlaying = false;
    try {
      wasPlaying = _backend.status.playing;
      if (wasPlaying) await _backend.pause();
    } on StateError {
      // The backend was disposed by its owner; still save what we know.
    }
    final position = _backend.status.phase == BackendPhase.idle
        ? _state.position
        : a.timeline.fromFilePosition(_backend.currentIndex, _backend.position);
    _writer.savePosition(a.bookId, position);
    if (wasPlaying) _writer.recordPause(a.bookId);
    await _writer.flush();
  }

  /// Unloads the backend so a previous book cannot keep playing under a
  /// failed load.
  Future<void> _unloadBackend() async {
    if (_backend.status.phase != BackendPhase.idle) await _backend.stop();
  }

  // State.

  void _showSeekTarget(_ActiveBook a, Duration requested) {
    final target = a.timeline.clampPosition(requested);
    _seekTarget = target;
    _setState(
      _state.copyWith(
        position: target,
        fileIndex: a.timeline.toFilePosition(target).index,
        error: _state.error,
      ),
    );
  }

  /// Rebuilds the state of the active book from the backend's getters.
  void _reconcile({bool allowBackwards = false}) {
    final a = _active;
    if (a == null || _disposed) return;
    final timeline = a.timeline;
    final status = _statusFrom(_backend.status, _state.status);
    Duration position;
    int fileIndex;
    final target = _seekTarget;
    if (_seekPending && target != null) {
      position = timeline.clampPosition(target);
      fileIndex = timeline.toFilePosition(position).index;
    } else {
      fileIndex = _backend.currentIndex.clamp(0, timeline.fileCount - 1);
      position = timeline.fromFilePosition(fileIndex, _backend.position);
      final sameBook = _state.bookId == a.bookId;
      if (!allowBackwards &&
          !_timelineChanged &&
          sameBook &&
          position < _state.position) {
        position = _state.position;
        fileIndex = _state.fileIndex;
      }
    }
    _timelineChanged = false;
    _setState(
      _state.copyWith(
        status: status,
        position: position,
        fileIndex: fileIndex,
        timeline: timeline,
        error: status == PlaybackStatus.error ? _backendError(a) : null,
      ),
    );
  }

  static PlaybackStatus _statusFrom(BackendStatus b, PlaybackStatus current) {
    PlaybackStatus stopped() =>
        current == PlaybackStatus.ready || current == PlaybackStatus.loading
        ? PlaybackStatus.ready
        : PlaybackStatus.paused;
    return switch (b.phase) {
      BackendPhase.idle => PlaybackStatus.idle,
      BackendPhase.failed => PlaybackStatus.error,
      BackendPhase.completed => PlaybackStatus.completed,
      BackendPhase.loading || BackendPhase.buffering =>
        b.playing ? PlaybackStatus.buffering : stopped(),
      BackendPhase.ready => b.playing ? PlaybackStatus.playing : stopped(),
    };
  }

  PlaybackError _backendError(_ActiveBook a) {
    final e = _lastError;
    final index = e?.fileIndex ?? _backend.currentIndex;
    final files = a.book.files;
    return PlaybackError(
      switch (e?.kind) {
        BackendErrorKind.fileMissing => PlaybackErrorKind.fileMissing,
        BackendErrorKind.decode => PlaybackErrorKind.decode,
        BackendErrorKind.interrupted => PlaybackErrorKind.interrupted,
        BackendErrorKind.unknown || null => PlaybackErrorKind.unknown,
      },
      bookId: a.bookId,
      fileIndex: index,
      fileLocation: index >= 0 && index < files.length
          ? files[index].location
          : null,
      message: e?.message,
    );
  }

  void _fail(PlaybackErrorKind kind, {int? fileIndex, String? message}) {
    final bookId = _state.bookId ?? '';
    final files = _state.book?.files ?? const <PlayableFile>[];
    _setState(
      _state.copyWith(
        status: PlaybackStatus.error,
        error: PlaybackError(
          kind,
          bookId: bookId,
          fileIndex: fileIndex,
          fileLocation: fileIndex != null && fileIndex < files.length
              ? files[fileIndex].location
              : null,
          message: message,
        ),
      ),
    );
  }

  void _setState(PlaybackState next) {
    if (_disposed || next == _state) return;
    final previous = _state;
    _state = next;
    _states.add(next);
    final a = _active;
    if (a == null || next.bookId != a.bookId) {
      _cancelSaveTimer();
    } else if (next.isPlaying) {
      _startSaveTimer();
    } else {
      _cancelSaveTimer();
      if (previous.isPlaying && previous.bookId == next.bookId) {
        _savePosition();
        if (next.status == PlaybackStatus.paused) {
          // The clock, not the store, measures the pause in this session;
          // the store keeps the time for the next start.
          a
            ..pausedAt = _clock.now()
            ..rewindPending = true;
          _writer.recordPause(a.bookId);
        }
      }
    }
  }

  // Backend events.

  bool get _acceptingEvents {
    final a = _active;
    return !_disposed &&
        _current == null &&
        a != null &&
        a.generation == _generation;
  }

  void _onBackendChange() {
    if (_acceptingEvents) _reconcile();
  }

  void _onDuration(FileDuration d) {
    if (_disposed || _backendGeneration != _generation) return;
    final a = _active;
    if (a == null || a.generation != _generation) {
      // The load of this generation is still in flight.
      _pendingDurations.add(d);
      return;
    }
    final corrected = a.timeline.withCorrectedDuration(d.index, d.duration);
    if (identical(corrected, a.timeline)) return;
    a.timeline = corrected;
    _timelineChanged = true;
    if (_current == null) _reconcile(allowBackwards: true);
  }

  void _onError(BackendError e) {
    if (_disposed || _backendGeneration != _generation) return;
    _lastError = e;
    _onBackendChange();
  }

  // Persistence.

  void _savePosition() {
    final a = _active;
    if (a == null || _state.bookId != a.bookId) return;
    _writer.savePosition(a.bookId, _state.position);
  }

  /// Saves at least every [saveInterval] of audio, not of wall time: at
  /// speeds above 1 the wall-clock period shrinks accordingly (2x saves
  /// every 2.5 s with the default interval). Below 1x the period stays at
  /// [saveInterval] of wall time, which is less audio, so saves are only
  /// more frequent. A speed change restarts the timer ([_restartSaveTimer]).
  void _startSaveTimer() {
    if (_saveTimer != null) return;
    final speed = _state.speed < 1 ? 1.0 : _state.speed;
    final period = Duration(
      microseconds: (saveInterval.inMicroseconds / speed).floor(),
    );
    final gen = _generation;
    _saveTimer = _clock.scheduleRepeating(period, () {
      if (_activeFor(gen) == null) return;
      // Ticks may lag by one interval; read the backend unless a command
      // owns it right now.
      if (_current == null) _reconcile();
      _savePosition();
    });
  }

  void _restartSaveTimer() {
    _cancelSaveTimer();
    _startSaveTimer();
  }

  void _cancelSaveTimer() {
    _saveTimer?.cancel();
    _saveTimer = null;
  }
}

enum _Kind { load, play, pause, seek, chapter, speed, volume }

enum _ChapterJump { next, previous, toIndex }

final class _Command {
  _Command(this.kind, this.generation, this.body);

  final _Kind kind;
  final int generation;
  final Future<void> Function() body;
  final done = Completer<void>();
}

/// The book whose sources the backend holds.
final class _ActiveBook {
  _ActiveBook(this.bookId, this.book, this.timeline, this.generation);

  final String bookId;
  final PlayableBook book;
  BookTimeline timeline;
  final int generation;

  /// The book's own speed; null while it follows the global default.
  PlaybackSpeed? ownSpeed;

  /// When playback last paused (read from the store at load); null if never.
  DateTime? pausedAt;

  /// Whether the next resume rewinds: set by a pause and at load, cleared by
  /// that resume or by a seek while paused.
  bool rewindPending = false;
}

/// Runs store writes one at a time, in order, coalescing consecutive
/// position writes of the same book. Failures are swallowed.
final class _StoreWriter {
  _StoreWriter(this._store);

  final PlaybackStore _store;
  final _queue = ListQueue<_Write>();
  bool _running = false;
  Completer<void>? _idle;

  void savePosition(String bookId, Duration position) {
    final ms = position.inMilliseconds;
    final last = _queue.isEmpty ? null : _queue.last;
    if (last is _SavePosition && last.bookId == bookId) {
      last.positionMs = ms;
    } else {
      _queue.add(_SavePosition(bookId, ms));
    }
    _kick();
  }

  void setSpeed(String bookId, double speed) {
    _queue.add(_Other((s) => s.setSpeed(bookId, speed)));
    _kick();
  }

  void recordPause(String bookId) {
    _queue.add(_Other((s) => s.recordPause(bookId)));
    _kick();
  }

  void recordPlayed(String bookId) {
    _queue.add(_Other((s) => s.recordPlayed(bookId)));
    _kick();
  }

  /// Flushes the store after every queued write; completes when all are
  /// done.
  Future<void> flush() {
    _queue.add(_Other((s) => s.flush()));
    _kick();
    return (_idle ??= Completer<void>()).future;
  }

  void _kick() {
    if (_running) return;
    _running = true;
    unawaited(_drain());
  }

  Future<void> _drain() async {
    while (_queue.isNotEmpty) {
      final write = _queue.removeFirst();
      try {
        await write.run(_store);
      } on Object {
        // A lost write must not stop playback; the next save repeats it.
      }
    }
    _running = false;
    final idle = _idle;
    _idle = null;
    idle?.complete();
  }
}

sealed class _Write {
  Future<void> run(PlaybackStore store);
}

final class _SavePosition extends _Write {
  _SavePosition(this.bookId, this.positionMs);

  final String bookId;
  int positionMs;

  @override
  Future<void> run(PlaybackStore store) =>
      store.savePosition(bookId, positionMs);
}

final class _Other extends _Write {
  _Other(this._run);

  final Future<void> Function(PlaybackStore store) _run;

  @override
  Future<void> run(PlaybackStore store) => _run(store);
}
