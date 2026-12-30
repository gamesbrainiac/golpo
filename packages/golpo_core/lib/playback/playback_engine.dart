/// The playback state machine: one book at a time on one [AudioBackend].
library;

import 'dart:async';
import 'dart:collection';

import 'audio_backend.dart';
import 'book_source.dart';
import 'book_timeline.dart';
import 'bookmark_service.dart';
import 'clock.dart';
import 'play_queue.dart';
import 'playback_capabilities.dart';
import 'playback_limits.dart';
import 'playback_settings_store.dart';
import 'playback_speed.dart';
import 'playback_state.dart';
import 'playback_store.dart';
import 'position_saver.dart';
import 'skip_interval.dart';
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
/// - [unload] of the loaded book supersedes like [load] and ends with no
///   book; commands requested after it are no-ops until the next [load].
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
/// its target. Ticks never move the position backwards; only [seek], [load],
/// a move made on a remote output ([ExternallyMovedBackend]) and a duration
/// correction (which keeps the audio where it is but may
/// shift the book position of later files) can. Backend events are ignored
/// while a command runs (each command reconciles from the backend when it
/// ends) and when they belong to a book that is no longer current
/// (generation check).
///
/// **Persistence** is delegated to a [PositionSaver] (see it for the cadence,
/// durability and crash rules): the engine reports every position and play
/// state of the loaded book with its generation, and asks for saves when
/// playback stops (pause, end of book, error), after a seek or chapter jump,
/// on a speed change while playing, before another book is loaded, on
/// [dispose] and on the app lifecycle signals [onAppPaused] and
/// [onAppDetached]. While playing the saver also saves every [saveInterval]
/// of audio (never less often than every [saveInterval] of wall time). The
/// futures of [pause], [onAppPaused], [onAppDetached] and [dispose] complete
/// only when the position is durable in the store. Store failures are
/// swallowed: losing a position write must not stop playback.
///
/// **Speed**: [setSpeed] and [setDefaultSpeed] are commands on the same
/// queue (see their docs for the per-book and global rules). The effective
/// speed of a loaded book is its saved speed, else the global default.
///
/// **Volume boost** ([setVolumeBoost]) is a global setting, off by default,
/// offered only where [capabilities] say so. When on it sets the backend
/// volume to [volumeBoostGain] (capped at the backend's `maxVolume`); on
/// platforms without boost the engine calls `setVolume` only for ducking
/// (see Interruptions) and reports [volumeBoostAvailable] false. It is applied on [load] and when changed and
/// never touches position or speed.
///
/// **Smart rewind** ([smartRewind], [setSmartRewind]): the engine remembers
/// when playback last paused (wall time from the [Clock]; the time is also
/// written with `PlaybackStore.recordPause` and read back on [load], so it
/// survives a restart; after a crash while playing the stored time is that of
/// the last save, see [PositionSaver]). The first [play] after a pause or
/// load seeks back by the policy's amount (never before the start of the
/// book; chapters and files are crossed freely) and then starts, in the same
/// command, so nothing audible plays before the jump. It applies once. Any [seek] or
/// chapter jump that runs while paused cancels the pending rewind: the user
/// chose where to resume.
///
/// **Skips** ([skipBack], [skipForward]) are relative seeks queued like the
/// chapter commands: the amount is applied to the position the earlier
/// commands left, so every press counts (five quick [skipForward] presses
/// move five intervals, where back-to-back [seek]s keep only the newest).
/// They clamp to the book, cross files and chapters, keep the play state,
/// save like a seek and, like a seek, cancel a pending smart rewind when made
/// while paused. The intervals ([skipBackInterval], [skipForwardInterval],
/// changed with [setSkipBackInterval] and [setSkipForwardInterval]) are
/// global, validated against [allowedSkipSeconds] and saved in the settings
/// store; a change applies to the next press.
///
/// **Interruptions** (driven by `AudioSessionController`): [setDucked]
/// lowers the volume to [duckVolume] of its level for a short sound and
/// restores it, on every platform (also where boost is unavailable). An
/// [activateSession] callback, when given, runs before sound starts ([play],
/// [retry], [skipFile]); when it reports false (the system refused, say
/// during a call) the backend is not started and the state stays paused, with
/// a pending smart rewind kept for the next play.
///
/// **Automatic bookmarks** (with a [BookmarkService]): playback that starts
/// from a stopped state adds an automatic bookmark at the position it
/// resumes from (before any smart rewind), when the on-play setting is on;
/// a [seek], chapter jump or skip that moves by MORE than the skip interval
/// of its direction (back: skip back, forward: skip forward) adds one at the
/// position it left, when the on-skip setting is on. The skip buttons move
/// exactly one interval, so they never add one. The bookmark is written
/// after the move or start (never delaying sound) and a failure to write it
/// is swallowed. The service de-duplicates per second and keeps 20 per book.
///
/// **Play while downloading** (design decision 8): at [load] the engine
/// watches [BookSource.watchAvailableFiles] and hands the player only the
/// leading complete files (`FileAvailability.playableFiles`); the timeline,
/// total, remaining times and chapters still cover the whole book from its
/// metadata (`PlaybackState.totalIsPartial` says when unknown lengths are
/// missing from it). Completeness arrives as stream events, never by
/// polling; the watch is cancelled when the book is left, unloaded or the
/// engine disposed, and events of a book that is no longer loaded are
/// ignored.
///
/// - Reaching the end of the complete files while playing, or a seek,
///   chapter jump, skip or file skip into audio that is not complete,
///   enters [PlaybackStatus.waiting]: the position is held there, the play
///   intent kept and the position saved; it resumes by itself (no smart
///   rewind: nothing was paused) when the source reports the file. The same
///   move while paused holds the position paused. The book is never
///   reported finished (`completed`) before its last file played.
/// - A file that completes while the one before it plays is appended to the
///   player without a gap (on an [UpdatableAudioBackend]; another backend
///   gets the longer list reloaded when nothing plays, at the end of the
///   loaded files, or with a seek).
/// - [pause] while waiting cancels the intent (the next [play] rewinds by
///   the time since sound stopped and waits again if it is still missing).
/// - With no complete file the book loads `ready` with
///   `PlaybackState.canPlay` false and [play] is a no-op.
/// - Without any report (progress or completion) for
///   [PlaybackLimits.waitingStallTimeout] a wait shows
///   `PlaybackState.stalled` and offers [keepWaiting] or stop ([pause]).
/// - A stream error (the download failed or was cancelled) is an error
///   state once the position needs a missing file (at once while waiting):
///   `missingFiles` with [retry] (which watches the source again), or
///   `unknownBook`.
/// - [replaceSource] moves the loaded book to another source (the finished
///   download handed to the library: same files, new locations) without a
///   restart.
/// - The sleep timer keeps counting while waiting and its pause wins.
/// - Gap, left to the owner: the design keys positions by the book id given
///   at enqueue, but the library [PlaybackStore] knows a book only after the
///   hand-off. A downloading book the store does not know still plays (from
///   0:00); its position writes fail and are swallowed like any store
///   failure, so they are lost until the hand-off.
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
    this._bookmarks,
    PlayQueue? queue,
    this.capabilities = const PlaybackCapabilities(),
    double defaultSpeed = 1.0,
    this.saveInterval = const Duration(seconds: 5),
    this.activateSession,
  }) : queue = queue ?? PlayQueue(),
       _defaultSpeed = PlaybackSpeed.of(defaultSpeed),
       _defaultKnown = settings == null,
       _boostKnown = settings == null,
       _rewindKnown = settings == null,
       _settings =
           settings ??
           InMemoryPlaybackSettingsStore(PlaybackSpeed.of(defaultSpeed)) {
    final backend = _backend;
    _subscriptions = [
      if (backend is ExternallyMovedBackend)
        backend.externalMoves.listen((_) => _onExternalMove()),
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

  /// The explicit play queue; its head starts when a book ends with auto-play
  /// on, before the folder's next book.
  final PlayQueue queue;

  /// What the platform supports.
  final PlaybackCapabilities capabilities;

  /// Activates the platform audio session before sound starts; false when
  /// the system refuses. Null where there is no session (tests, desktop).
  final Future<bool> Function()? activateSession;

  /// The share of the normal volume kept while ducked: about -14 dB, the
  /// level of Android's own automatic ducking.
  static const double duckVolume = 0.2;

  /// Whether the volume is lowered for a short sound ([setDucked]).
  bool get ducked => _ducked;
  bool _ducked = false;

  /// Whether the volume boost setting exists on this platform; false means
  /// the UI hides it.
  bool get volumeBoostAvailable => capabilities.supportsVolumeBoost;

  /// Whether boost is on. Always false where it is unavailable, whatever the
  /// stored value.
  bool get volumeBoost => volumeBoostAvailable && _boost;

  /// The smart rewind policy in effect.
  SmartRewindPolicy get smartRewind => _rewind;

  /// How far [skipBack] moves; 15 s until changed.
  Duration get skipBackInterval => _skipBack;

  /// How far [skipForward] moves; 30 s until changed.
  Duration get skipForwardInterval => _skipForward;

  /// At most this much audio is played between periodic position saves.
  final Duration saveInterval;

  final AudioBackend _backend;
  final PlaybackStore _store;
  BookSource _source;
  final Clock _clock;
  final PlaybackSettingsStore _settings;

  /// Where automatic bookmarks go; null means the engine makes none.
  final BookmarkService? _bookmarks;
  PlaybackSpeed _defaultSpeed;

  /// Whether [_defaultSpeed] is the settings' value (read or set) and not
  /// just the constructor's placeholder.
  bool _defaultKnown;

  bool _boost = false;
  bool _boostKnown;
  SmartRewindPolicy _rewind = SmartRewindPolicy.standard();
  bool _rewindKnown;
  Duration _skipBack = defaultSkipBack;
  bool _skipBackKnown = false;
  Duration _skipForward = defaultSkipForward;
  bool _skipForwardKnown = false;

  /// The volume last handed to the backend by the engine.
  double _appliedVolume = 1.0;

  /// Serialises settings writes; failures are swallowed like store writes.
  Future<void> _settingsWrites = Future.value();

  /// Owns every progress write, so positions, pause times, speeds and played
  /// times reach the store in order.
  late final PositionSaver _saver = PositionSaver(
    store: _store,
    clock: _clock,
    interval: saveInterval,
    refresh: _refreshForSave,
  );
  late final List<StreamSubscription<Object?>> _subscriptions;
  final _states = StreamController<PlaybackState>.broadcast();
  final _settingsChanges = StreamController<void>.broadcast();

  PlaybackState _state = PlaybackState.initial;

  final _queue = ListQueue<_Command>();
  _Command? _current;

  /// The book of the newest [load] request, until [unload] releases it.
  String? _requestedBookId;

  /// Bumped by every [load] and [unload] request and by [dispose]. Commands, async
  /// continuations and timers carry the generation they were made in and do
  /// nothing once it is no longer current.
  int _generation = 0;

  /// The generation whose source list was last handed to the backend.
  int _backendGeneration = -1;

  _ActiveBook? _active;
  final List<FileDuration> _pendingDurations = [];
  BackendError? _lastError;

  /// Whether the next reconcile may show an earlier position without a seek:
  /// the timeline was corrected or the backend was moved from outside.
  bool _timelineChanged = false;

  Duration? _seekTarget;
  bool _seekInFlight = false;

  bool _disposed = false;
  Future<void>? _disposing;

  /// The current state.
  PlaybackState get state => _state;

  /// Emits every change of [state] (asynchronously, without replay). Closes
  /// on [dispose].
  Stream<PlaybackState> get states => _states.stream;

  /// Emits when a setting that [states] do not carry changes: the skip
  /// intervals, the smart rewind policy and volume boost (asynchronously,
  /// without replay, once per call that changed a value). Lets the UI and the
  /// media session refresh labels. Closes on [dispose].
  Stream<void> get settingsChanges => _settingsChanges.stream;

  /// Whether a [load] was ever requested of this engine (or it was
  /// disposed). True from the moment [load] is called, before the load
  /// shows in [state], so a caller that must not replace the user's choice
  /// (the restore after process death, `PlaybackRestorer`) checks it in the
  /// same synchronous step as its own [load].
  bool get loadRequested => _generation != 0;

  /// Opens [bookId], restores its saved position and speed and prepares the
  /// backend paused ([PlaybackStatus.ready]). The current book, if any, is
  /// paused and its position saved first. Supersedes earlier commands.
  Future<void> load(String bookId) {
    if (_disposed) return Future.value();
    final gen = ++_generation;
    _requestedBookId = bookId;
    return _enqueue(_Kind.load, gen, () => _runLoad(bookId, gen));
  }

  /// Stops [bookId] and returns to the no-book state
  /// ([PlaybackState.initial]) when it is the loaded book or the book being
  /// loaded; a no-op for any other book (and when nothing is loaded).
  ///
  /// The sound stops, the position is saved and flushed (a pause is recorded
  /// when it was playing), the backend releases its sources, and the state
  /// becomes [PlaybackStatus.idle] with no book, which a media session
  /// publishes as the idle state (no notification). Like [load] it supersedes
  /// earlier commands: a load still running stops at its next step, queued
  /// commands are dropped and late backend events of the book are ignored.
  /// Works in every state, `loading`, `buffering` and `error` included. A
  /// later [load] supersedes it in turn. Completes when the position is
  /// durable in the store.
  Future<void> unload(String bookId) {
    if (_disposed || _requestedBookId != bookId) return Future.value();
    _requestedBookId = null;
    final gen = ++_generation;
    return _enqueue(_Kind.unload, gen, () => _runUnload(gen));
  }

  /// Starts or resumes playback from the current position. A no-op without a
  /// loaded book, when already playing, and in `completed` or `error` (use
  /// [retry] or [skipFile] in `error`; replay belongs to a later task).
  Future<void> play() => _command(_Kind.play, _runPlay);

  /// Tries again after an error that offers `PlaybackError.canRetry`, and
  /// starts playback when it works. A no-op in any other state.
  ///
  /// - A book that could not be opened (files reported missing by the
  ///   [BookSource]) is opened again from its saved position.
  /// - A file error of an opened book first asks the [BookSource] whether the
  ///   file is back (a missing file still reported missing ends the retry
  ///   with the state unchanged), then seeks the backend to the position where
  ///   playback stopped and plays from there. If the backend fails again the
  ///   state is the same error as before (same file, kind and position).
  ///
  /// It is a command like any other: queued behind earlier ones, and
  /// superseded by a later [load]. Nothing retries by itself, neither on a
  /// timer nor when [BookSource.watchAvailableFiles] reports the file: the
  /// listener decides.
  Future<void> retry() => _command(_Kind.retry, _runRetry);

  /// Continues with the file after the broken one, when the error offers
  /// `PlaybackError.canSkip` (a missing or undecodable file that is not the
  /// last), and starts playback there. The position jumps to the start of the
  /// next file and is saved like a seek; the skipped file is not played or
  /// marked as heard, and the listener can seek back into it and meet the
  /// error again. If the next file fails too, the error names that file. A
  /// no-op in any other state.
  Future<void> skipFile() => _command(_Kind.skip, _runSkip);

  /// The listener chose to keep waiting for a stalled download
  /// (`WaitingAction.keepWaiting`): clears `PlaybackState.stalled` and
  /// starts the stall clock again. A no-op unless stalled. Stopping instead
  /// is [pause].
  Future<void> keepWaiting() => _command(_Kind.wait, _runKeepWaiting);

  /// Makes [source] the engine's [BookSource] from now on, moving the loaded
  /// book onto it without an audible restart or position jump: the switch
  /// of a finished download from its staging files to the library's copy.
  ///
  /// The loaded book is opened from [source] and its availability watched
  /// there. The switch is refused (false; nothing changes, the old source
  /// stays) when the book cannot be opened or watched there, when its files
  /// differ (another count, or a stored length that differs by more than
  /// [PlaybackLimits.relocationDurationTolerance] where both are known), or
  /// when fewer files are complete than the player already holds. Otherwise
  /// (true) the position, play state (playing, paused or waiting) and
  /// timeline corrections are kept, the player takes the new locations (on
  /// an [UpdatableAudioBackend] the current file plays on; another backend
  /// is reloaded at the position, a short gap), a wait resumes when the new
  /// source has the file, and the position is saved. Without a loaded book
  /// the source is simply replaced. Queued like any command; a later [load]
  /// drops it (false).
  Future<bool> replaceSource(BookSource source) {
    if (_disposed) return Future.value(false);
    var replaced = false;
    return _command(_Kind.source, (gen) async {
      replaced = await _runReplaceSource(source, gen);
    }).then((_) => replaced);
  }

  /// Pauses, keeping the position, and saves it. A no-op without a book.
  /// Completes when the paused position is durable in the store (the flush
  /// runs outside the command queue, so a slow store delays only this
  /// future, not later commands).
  Future<void> pause() =>
      _command(_Kind.pause, _runPause).then((_) => _saver.flush());

  /// The app moved to the background: saves the current position and flushes
  /// the store, also while playing. Playback is not touched (background
  /// playback continues). The future completes when the position is durable.
  /// The app calls this on `AppLifecycleState.paused` (and may on `hidden`).
  Future<void> onAppPaused() => _lifecycleSave(SaveTrigger.appPaused);

  /// The app is about to be destroyed: like [onAppPaused]. The app calls
  /// this on `AppLifecycleState.detached`; [dispose] still flushes as well.
  Future<void> onAppDetached() => _lifecycleSave(SaveTrigger.appDetached);

  Future<void> _lifecycleSave(SaveTrigger trigger) {
    if (_disposed) return Future.value();
    final a = _activeFor(_generation);
    if (a == null) return _saver.flush();
    // Read the backend unless a command owns it right now (then the state
    // already shows where the command is taking playback).
    if (_current == null) _reconcile();
    return _saver.save(a.bookId, a.generation, trigger);
  }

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
    final changed = volumeBoost != on;
    _boost = on;
    _boostKnown = true;
    if (changed) _settingsChanges.add(null);
    final write = _writeSetting(() => _settings.setVolumeBoost(on: on));
    final applied = _command(_Kind.volume, (gen) => _applyVolume());
    return Future.wait([write, applied]).then((_) {});
  }

  /// The share of the player's own gain kept by the sleep timer's fade, 0 to
  /// 1; 1.0 outside a fade.
  double get fadeGain => _fadeGain;
  double _fadeGain = 1.0;

  /// Sets the sleep timer's fade as a share (0 to 1, clamped) of the
  /// player's own gain; the system volume is untouched. Not saved; 1.0
  /// restores the gain. Queued like [setDucked]; works without a book.
  Future<void> setFadeGain(double gain) {
    if (_disposed) return Future.value();
    _fadeGain = gain.clamp(0.0, 1.0);
    return _command(_Kind.volume, (gen) => _applyVolume());
  }

  /// Lowers the volume to [duckVolume] of its level while [ducked], and
  /// restores it afterwards. Not saved; position, speed and play state are
  /// untouched. Queued like the other commands; works without a book.
  Future<void> setDucked({required bool ducked}) {
    if (_disposed) return Future.value();
    _ducked = ducked;
    return _command(_Kind.volume, (gen) => _applyVolume());
  }

  /// Replaces the smart rewind policy (use [SmartRewindPolicy.withEnabled]
  /// to switch it off) and saves it. Takes effect at once, also for a pause
  /// that is already running.
  Future<void> setSmartRewind(SmartRewindPolicy policy) {
    if (_disposed) return Future.value();
    final changed = _rewind != policy;
    _rewind = policy;
    _rewindKnown = true;
    if (changed) _settingsChanges.add(null);
    return _writeSetting(() => _settings.setSmartRewind(policy));
  }

  /// Moves back by the skip back interval from the current position, to
  /// the start of the book at the earliest. A no-op without a book.
  Future<void> skipBack() => _skipCommand(forward: false);

  /// Moves forward by the skip forward interval from the current position,
  /// to the end of the book at the latest. A no-op without a book.
  Future<void> skipForward() => _skipCommand(forward: true);

  /// Sets the skip back interval (global, saved). Throws [ArgumentError]
  /// unless [interval] is in [allowedSkipSeconds]. Applies to the next press.
  Future<void> setSkipBackInterval(Duration interval) {
    checkSkipInterval(interval);
    if (_disposed) return Future.value();
    final changed = _skipBack != interval;
    _skipBack = interval;
    _skipBackKnown = true;
    if (changed) _settingsChanges.add(null);
    return _writeSetting(() => _settings.setSkipBack(interval));
  }

  /// Sets the skip forward interval (global, saved). Throws [ArgumentError]
  /// unless [interval] is in [allowedSkipSeconds]. Applies to the next press.
  Future<void> setSkipForwardInterval(Duration interval) {
    checkSkipInterval(interval);
    if (_disposed) return Future.value();
    final changed = _skipForward != interval;
    _skipForward = interval;
    _skipForwardKnown = true;
    if (changed) _settingsChanges.add(null);
    return _writeSetting(() => _settings.setSkipForward(interval));
  }

  /// A press uses the interval in effect when it was made; before the
  /// settings were read (a press right behind [load]) the interval is
  /// resolved when the command runs.
  Future<void> _skipCommand({required bool forward}) {
    final known = forward ? _skipForwardKnown : _skipBackKnown;
    final Duration? interval = known
        ? (forward ? _skipForward : _skipBack)
        : null;
    return _command(_Kind.skipBy, (gen) => _runSkipBy(forward, interval, gen));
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
          _fail(
            PlaybackErrorKind.unknown,
            position: _state.book == null ? null : _state.position,
            canRetry: _state.bookId != null,
            message: e.toString(),
          );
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
    _AvailabilityWatch? watch;
    try {
      await _runLoadWatching(bookId, gen, (w) => watch = w);
    } finally {
      // A load that did not end with the book active drops its watch.
      final w = watch;
      if (w != null && !identical(_active?.watch, w)) unawaited(w.cancel());
    }
  }

  Future<void> _runLoadWatching(
    String bookId,
    int gen,
    void Function(_AvailabilityWatch) watching,
  ) async {
    await _leaveActive(SaveTrigger.bookSwitch);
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
    final _AvailabilityWatch watch;
    try {
      book = await _source.open(bookId);
      if (gen != _generation) return;
      watch = _AvailabilityWatch(_source, bookId);
      watching(watch);
      await watch.first;
      if (gen != _generation) return;
      final failed = watch.failure;
      if (failed != null) throw _asSourceException(failed, bookId);
      saved = await _store.load(bookId);
    } on BookSourceException catch (e) {
      if (gen != _generation) return;
      await _unloadBackend();
      if (gen != _generation) return;
      final missing = e.failure == BookSourceFailure.missingFiles;
      // The book could not be opened, so there is no timeline: report the
      // saved position as it is, so the UI can show where the book stands.
      Duration? savedAt;
      if (missing) {
        try {
          final s = await _store.load(bookId);
          if (s != null) savedAt = Duration(milliseconds: s.positionMs);
        } on Object {
          // The position stays unknown in the error.
        }
        if (gen != _generation) return;
      }
      _fail(
        switch (e.failure) {
          BookSourceFailure.unknownBook => PlaybackErrorKind.unknownBook,
          BookSourceFailure.noFiles => PlaybackErrorKind.noFiles,
          BookSourceFailure.missingFiles =>
            e.notDownloaded
                ? PlaybackErrorKind.notDownloaded
                : PlaybackErrorKind.missingFiles,
        },
        fileIndex: e.missingIndexes.isEmpty ? null : e.missingIndexes.first,
        fileName: e.missingNames.isEmpty ? null : e.missingNames.first,
        position: savedAt,
        canRetry: missing,
        message: e.toString(),
      );
      return;
    }
    if (gen != _generation) return;
    final availability = FileAvailability(
      book.files.length,
      watch.files ?? const {},
    );
    if (saved == null && availability.isComplete) {
      await _unloadBackend();
      if (gen != _generation) return;
      _fail(PlaybackErrorKind.unknownBook, message: 'Not in the store.');
      return;
    }
    // A downloading book may not be in the store before its hand-off (see
    // the class doc): it starts at 0:00 and its writes fail quietly.
    final stored = saved ?? SavedPlayback(bookId: bookId);

    var timeline = BookTimeline.fromBook(book);
    await _readSettings();
    if (gen != _generation) return;
    final ownSpeed = stored.speed == null
        ? null
        : PlaybackSpeed.of(stored.speed!);
    final speed = (ownSpeed ?? _defaultSpeed).value;
    final start = timeline.clampPosition(
      Duration(milliseconds: stored.positionMs),
    );
    final playable = availability.playableFiles;
    final hold = _holdsAt(timeline, playable, start);
    await _backend.setSpeed(speed);
    if (gen != _generation) return;
    await _applyVolume();
    if (gen != _generation) return;
    // Duration reports from here on belong to this book (see _onDuration).
    _backendGeneration = gen;
    if (playable == 0) {
      // Nothing can play yet; the player gets the files as they complete.
      await _unloadBackend();
    } else {
      final at = hold
          ? FilePosition(playable - 1, timeline.fileDuration(playable - 1))
          : timeline.toFilePosition(start);
      await _backend.load(
        [
          for (var i = 0; i < playable; i++)
            BackendSource(book.files[i].location),
        ],
        index: at.index,
        position: at.offset,
      );
    }
    if (gen != _generation) return;
    for (final d in _pendingDurations) {
      timeline = timeline.withCorrectedDuration(d.index, d.duration);
    }
    _pendingDurations.clear();
    final a = _active =
        _ActiveBook(bookId, book, timeline, gen, watch, availability)
          ..ownSpeed = ownSpeed
          ..finished = stored.finished
          ..pausedAt = stored.lastPauseAt
          ..rewindPending = stored.lastPauseAt != null
          ..loaded = playable
          ..held = hold ? start : null;
    _saver.begin(bookId, gen, Duration(milliseconds: stored.positionMs));
    _setState(
      PlaybackState(
        status: PlaybackStatus.loading,
        bookId: bookId,
        book: book,
        timeline: timeline,
        position: timeline.clampPosition(start),
        fileIndex: timeline.toFilePosition(start).index,
        speed: speed,
        availability: availability,
      ),
    );
    _reconcile(allowBackwards: true);
    watch.attach(() => _onAvailability(a, watch));
  }

  /// Whether [position] needs a file past the [playable] leading complete
  /// files of [timeline], so the engine holds it instead of playing.
  static bool _holdsAt(
    BookTimeline timeline,
    int playable,
    Duration position,
  ) =>
      playable < timeline.fileCount && position >= timeline.fileStart(playable);

  bool _needsHold(_ActiveBook a, Duration position) =>
      _holdsAt(a.timeline, a.playable, position);

  Future<void> _runUnload(int gen) async {
    await _leaveActive(SaveTrigger.unload);
    if (gen != _generation) return;
    await _unloadBackend();
    if (gen != _generation) return;
    _seekTarget = null;
    _lastError = null;
    _pendingDurations.clear();
    _setState(PlaybackState.initial);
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
    if (!_skipBackKnown) {
      try {
        final read = await _settings.skipBack();
        if (!_skipBackKnown) {
          _skipBack = read;
          _skipBackKnown = true;
        }
      } on Object {
        // Keep the default.
      }
    }
    if (!_skipForwardKnown) {
      try {
        final read = await _settings.skipForward();
        if (!_skipForwardKnown) {
          _skipForward = read;
          _skipForwardKnown = true;
        }
      } on Object {
        // Keep the default.
      }
    }
  }

  /// Hands the boost gain (lowered while [ducked]) to the backend when it
  /// differs from what was last handed over. Without boost and ducking the
  /// target is 1.0, which the backend already has, so platforms without
  /// boost see `setVolume` only for ducking.
  Future<void> _applyVolume() async {
    final level = volumeBoost
        ? (volumeBoostGain < _backend.maxVolume
              ? volumeBoostGain
              : _backend.maxVolume)
        : 1.0;
    final target = (_ducked ? level * duckVolume : level) * _fadeGain;
    if (target == _appliedVolume) return;
    await _backend.setVolume(target);
    _appliedVolume = target;
  }

  Future<void> _runSetSpeed(PlaybackSpeed speed, int gen) async {
    final a = _activeFor(gen);
    if (a == null) return;
    a.ownSpeed = speed;
    unawaited(_saver.write((s) => s.setSpeed(a.bookId, speed.value)));
    await _applySpeed(a, speed, gen);
  }

  Future<void> _runDefaultSpeed(int gen) async {
    final a = _activeFor(gen);
    if (a == null || a.ownSpeed != null) return;
    await _applySpeed(a, _defaultSpeed, gen);
  }

  /// Hands [speed] to the backend and the state (the state change reaches
  /// the saver, which saves and restarts its cadence while playing).
  Future<void> _applySpeed(_ActiveBook a, PlaybackSpeed speed, int gen) async {
    if (_backend.status.phase != BackendPhase.idle) {
      await _backend.setSpeed(speed.value);
      if (_activeFor(gen) == null) return;
    }
    _reconcile();
    _setState(_state.copyWith(speed: speed.value, error: _state.error));
  }

  Future<void> _runPlay(int gen) async {
    final a = _activeFor(gen);
    if (a == null) return;
    final status = _state.status;
    if (status == PlaybackStatus.error) return;
    // A downloading book without a complete first file cannot play yet.
    if (a.playable == 0) return;
    if (a.held != null) {
      await _playHeld(a, gen);
      return;
    }
    if (a.finished || status == PlaybackStatus.completed) {
      // Replay: a finished book starts again from 0:00 and is no longer
      // finished (the seek clears the flag).
      await _moveTo(a, Duration.zero, gen);
      if (_activeFor(gen) == null) return;
      a.rewindPending = false;
    }
    if (!_backend.status.playing) {
      final resumeFrom = _audioPosition(a);
      final active = await _activate();
      if (_activeFor(gen) == null) return;
      if (!active) {
        _reconcile();
        return;
      }
      await _applySmartRewind(a, gen);
      if (_activeFor(gen) == null) return;
      await _backend.play();
      if (_activeFor(gen) == null) return;
      await _autoBookmark(a.bookId, resumeFrom, _settings.autoBookmarkOnPlay);
      if (_activeFor(gen) == null) return;
    }
    _reconcile();
    if (_state.isPlaying) {
      unawaited(_saver.write((s) => s.recordPlayed(a.bookId)));
    }
  }

  /// Play while the position is held in audio that is not complete: the
  /// intent is set (waiting), a pending smart rewind may move back into the
  /// complete audio (and play there), and a file that completed while
  /// paused plays at once.
  Future<void> _playHeld(_ActiveBook a, int gen) async {
    final wasWaiting = a.wantPlay;
    final resumeFrom = _audioPosition(a);
    a.wantPlay = true;
    await _applySmartRewind(a, gen);
    if (_activeFor(gen) == null) return;
    final held = a.held;
    if (held != null && a.sourceFailure == null && !_needsHold(a, held)) {
      await _moveTo(a, held, gen, automatic: true);
      if (_activeFor(gen) == null) return;
    }
    _reconcile();
    if (wasWaiting || _state.status != PlaybackStatus.playing) return;
    await _autoBookmark(a.bookId, resumeFrom, _settings.autoBookmarkOnPlay);
    if (_activeFor(gen) == null) return;
    unawaited(_saver.write((s) => s.recordPlayed(a.bookId)));
  }

  Future<void> _runKeepWaiting(int gen) async {
    final a = _activeFor(gen);
    if (a == null || !a.stalled) return;
    _restartStall(a);
    _reconcile();
  }

  Future<void> _runRetry(int gen) async {
    if (_disposed || gen != _generation) return;
    final error = _state.error;
    if (_state.status != PlaybackStatus.error ||
        error == null ||
        !error.canRetry) {
      return;
    }
    final a = _activeFor(gen);
    if (a == null) {
      // The book never opened: open it again from the saved position.
      final id = _state.bookId;
      if (id == null) return;
      await _runLoad(id, gen);
      if (_activeFor(gen) == null) return;
      await _startAfterRecovery(gen);
      return;
    }
    if (a.sourceFailure != null) {
      // The download stopped: watch the source again (it may have been
      // restarted). Still failing leaves the state unchanged.
      final watch = _AvailabilityWatch(_source, a.bookId);
      await watch.first;
      final files = watch.files;
      if (_activeFor(gen) == null || watch.failure != null || files == null) {
        unawaited(watch.cancel());
        return;
      }
      final old = a.watch;
      a
        ..watch = watch
        ..availability = FileAvailability(a.timeline.fileCount, files)
        ..sourceFailure = null;
      unawaited(old.cancel());
      watch.attach(() => _onAvailability(a, watch));
      await _growBackend(a, gen);
      if (_activeFor(gen) == null) return;
    }
    if (error.kind == PlaybackErrorKind.fileMissing ||
        error.kind == PlaybackErrorKind.decode) {
      // Is the file back? Only a source that still reports it missing stops
      // the retry here; any other answer leaves the verdict to the backend.
      try {
        await _source.open(a.bookId);
      } on BookSourceException catch (e) {
        if (_activeFor(gen) == null) return;
        if (e.failure == BookSourceFailure.missingFiles &&
            error.fileIndex != null &&
            e.missingIndexes.contains(error.fileIndex)) {
          return;
        }
      } on Object {
        // Not conclusive.
      }
      if (_activeFor(gen) == null) return;
    }
    await _moveTo(a, error.position ?? _state.position, gen);
    if (_activeFor(gen) == null) return;
    await _startAfterRecovery(gen);
  }

  Future<void> _runSkip(int gen) async {
    final a = _activeFor(gen);
    final error = _state.error;
    if (a == null ||
        _state.status != PlaybackStatus.error ||
        error == null ||
        !error.canSkip) {
      return;
    }
    final next = (error.fileIndex ?? -1) + 1;
    if (next <= 0 || next >= a.timeline.fileCount) return;
    await _moveTo(a, a.timeline.fileStart(next), gen);
    if (_activeFor(gen) == null) return;
    await _startAfterRecovery(gen);
  }

  /// Starts sound after a retry or skip unless the backend failed again.
  Future<void> _startAfterRecovery(int gen) async {
    final a = _activeFor(gen);
    if (a == null || _state.status == PlaybackStatus.error) return;
    if (a.held != null) {
      // The recovery landed in audio that is not complete: wait for it.
      a.wantPlay = true;
      _reconcile();
      return;
    }
    if (!_backend.status.playing) {
      final active = await _activate();
      if (_activeFor(gen) == null) return;
      if (!active) {
        _reconcile();
        return;
      }
      await _backend.play();
      if (_activeFor(gen) == null) return;
    }
    _reconcile();
    if (_state.isPlaying) {
      unawaited(_saver.write((s) => s.recordPlayed(a.bookId)));
    }
  }

  /// Runs [activateSession]; a missing callback counts as success and a
  /// throwing one as a refusal.
  Future<bool> _activate() async {
    final activate = activateSession;
    if (activate == null) return true;
    try {
      return await activate();
    } on Object {
      return false;
    }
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
    final position = _audioPosition(a);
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
    final a = _activeFor(gen);
    if (a == null) return;
    if (a.held != null) {
      // Pause while waiting cancels the intent; the next play rewinds by
      // the time since sound stopped (recorded when the wait began).
      if (a.wantPlay) {
        a
          ..wantPlay = false
          ..rewindPending = true;
      }
      _reconcile();
      unawaited(_saver.save(a.bookId, gen, SaveTrigger.pause));
      return;
    }
    if (_backend.status.playing) {
      await _backend.pause();
      if (_activeFor(gen) == null) return;
    }
    _reconcile();
    // Playing to paused already saved through _setState; this covers a pause
    // while paused (nothing changed, so nothing is written). pause() awaits
    // the flush.
    unawaited(_saver.save(a.bookId, gen, SaveTrigger.pause));
  }

  Future<void> _runChapter(_ChapterJump jump, int index, int gen) async {
    final a = _activeFor(gen);
    if (a == null) return;
    final timeline = a.timeline;
    final chapters = timeline.chapters;
    if (chapters.isEmpty) return;
    // Where the audio is now: earlier commands have finished, so the backend
    // is the truth (the displayed position may already show a later seek).
    final position = _audioPosition(a);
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
    await _moveTo(
      a,
      chapters[target].start,
      gen,
      trigger: SaveTrigger.chapterChange,
      bookmarkLongMove: true,
    );
  }

  Future<void> _runSkipBy(bool forward, Duration? interval, int gen) async {
    final a = _activeFor(gen);
    if (a == null) return;
    final by = interval ?? (forward ? _skipForward : _skipBack);
    // Where the audio is now: earlier commands have finished, so the backend
    // is the truth (the displayed position may already show a later seek).
    final position = _audioPosition(a);
    await _moveTo(
      a,
      forward ? position + by : position - by,
      gen,
      bookmarkLongMove: true,
    );
  }

  Future<void> _runSeek(Duration requested, int gen) async {
    final a = _activeFor(gen);
    if (a == null) return;
    await _moveTo(a, requested, gen, bookmarkLongMove: true);
  }

  /// Where the audio is now (the backend is the truth; the displayed
  /// position may already show a seek target), or the held position while
  /// it waits for a file.
  Duration _audioPosition(_ActiveBook a) =>
      a.held ??
      (_backend.status.phase == BackendPhase.idle
          ? _state.position
          : a.timeline.fromFilePosition(
              _backend.currentIndex,
              _backend.position,
            ));

  /// Adds an automatic bookmark at [at] when [enabled] reads true. Never
  /// throws: a settings or storage failure only means no bookmark.
  Future<void> _autoBookmark(
    String bookId,
    Duration at,
    Future<bool> Function() enabled,
  ) async {
    final service = _bookmarks;
    if (service == null) return;
    try {
      if (!await enabled()) return;
      await service.addAutomatic(bookId, at.inMilliseconds);
    } on Object {
      // A missing bookmark must not disturb playback.
    }
  }

  /// Seeks the backend. A user move (anything but the smart [rewind] or an
  /// [automatic] resume) made while paused cancels the pending smart rewind.
  ///
  /// A target in audio that is not complete is held instead (waiting when
  /// play was wanted; the backend is paused); a target in complete audio
  /// ends a hold, and a wait plays on from there.
  Future<void> _moveTo(
    _ActiveBook a,
    Duration requested,
    int gen, {
    bool rewind = false,
    bool automatic = false,
    SaveTrigger trigger = SaveTrigger.seek,
    bool bookmarkLongMove = false,
  }) async {
    if (!rewind && !automatic && !_backend.status.playing) {
      a.rewindPending = false;
    }
    final resume = a.held != null && a.wantPlay;
    final from = bookmarkLongMove ? _audioPosition(a) : Duration.zero;
    if (a.finished) {
      // Seeking or restarting a finished book un-finishes it (the store
      // restores the position it had before; the seek then saves the new one).
      a.finished = false;
      unawaited(_saver.write((s) => s.markUnfinished(a.bookId)));
    }
    final target = a.timeline.clampPosition(requested);
    _showSeekTarget(a, target);
    // A failure of this seek is reported afresh; the old one is history.
    _lastError = null;
    _seekInFlight = true;
    try {
      if (_needsHold(a, target)) {
        final intent = resume || _backend.status.playing;
        if (_backend.status.playing) await _backend.pause();
        if (_activeFor(gen) == null) return;
        a
          ..held = target
          ..wantPlay = intent;
        _restartStall(a);
      } else {
        a
          ..held = null
          ..wantPlay = false;
        _restartStall(a);
        if (a.playable > a.loaded) {
          await _growBackend(a, gen, force: true);
          if (_activeFor(gen) == null) return;
        }
        final at = a.timeline.toFilePosition(target);
        await _backend.seek(at.index, at.offset);
        if (_activeFor(gen) == null) return;
        if (resume && !_backend.status.playing) {
          final active = await _activate();
          if (_activeFor(gen) == null) return;
          if (active) await _backend.play();
        }
      }
    } finally {
      _seekInFlight = false;
    }
    if (_activeFor(gen) == null) return;
    _reconcile(allowBackwards: true);
    if (!_seekPending) unawaited(_saver.save(a.bookId, gen, trigger));
    if (bookmarkLongMove) {
      final forward = target > from;
      final limit = forward ? _skipForward : _skipBack;
      if ((target - from).abs() > limit) {
        await _autoBookmark(a.bookId, from, _settings.autoBookmarkOnSkip);
      }
    }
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
    await _settingsWrites;
    try {
      await _leaveActive(SaveTrigger.dispose);
    } on Object {
      // The owner may have disposed the backend first; nothing to pause.
    }
    await _saver.dispose();
    for (final s in _subscriptions) {
      await s.cancel();
    }
    await _states.close();
    await _settingsChanges.close();
  }

  /// Pauses the loaded book, saves its position under its own id (recording
  /// a pause when it was playing) and flushes the store. Afterwards no book
  /// is active, so its events are ignored.
  Future<void> _leaveActive(SaveTrigger trigger) async {
    final a = _active;
    if (a == null) return;
    _active = null;
    try {
      if (_backend.status.playing) await _backend.pause();
    } on StateError {
      // The backend was disposed by its owner; still save what we know.
    }
    _cancelStall(a);
    final position = _audioPosition(a);
    _saver.update(a.bookId, a.generation, position);
    // Not awaited: an async* source may finish cancelling only after its
    // pending await (a database read), and leaving must not wait for it.
    unawaited(a.watch.cancel());
    await _saver.end(a.bookId, a.generation, trigger);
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
    _saver.moved(a.bookId, a.generation);
    _setState(
      _state.copyWith(
        position: target,
        fileIndex: a.timeline.toFilePosition(target).index,
        error: _state.error,
      ),
    );
  }

  /// Rebuilds the state of the active book from the backend's getters, or
  /// from the held position while it waits for a file.
  void _reconcile({bool allowBackwards = false}) {
    final a = _active;
    if (a == null || _disposed) return;
    final timeline = a.timeline;
    if (a.held == null &&
        _backend.status.phase == BackendPhase.completed &&
        a.loaded < timeline.fileCount) {
      // The end of the loaded files, not of the book: wait at the boundary
      // (the backend completes only while playing).
      a
        ..held = timeline.fileStart(a.loaded)
        ..wantPlay = true;
      // A backend without updates gets the files that completed meanwhile
      // (in a microtask: this may run inside a backend event).
      if (a.playable > a.loaded) scheduleMicrotask(() => _queueAvailability(a));
    }
    final held = a.held;
    final PlaybackStatus status;
    PlaybackError? error;
    if (held == null) {
      status = _statusFrom(_backend.status, _state.status);
    } else if (a.sourceFailure != null) {
      status = PlaybackStatus.error;
    } else if (a.wantPlay) {
      status = PlaybackStatus.waiting;
    } else {
      final current = _state.status;
      status =
          current == PlaybackStatus.ready || current == PlaybackStatus.loading
          ? PlaybackStatus.ready
          : PlaybackStatus.paused;
    }
    Duration position;
    int fileIndex;
    final target = _seekTarget;
    if (_seekPending && target != null) {
      position = timeline.clampPosition(target);
      fileIndex = timeline.toFilePosition(position).index;
    } else if (held != null) {
      position = timeline.clampPosition(held);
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
    if (status == PlaybackStatus.error) {
      error = held != null
          ? _sourceError(a, position)
          : _backendError(a, position);
    }
    _timelineChanged = false;
    _syncStall(a, waiting: status == PlaybackStatus.waiting);
    _setState(
      _state.copyWith(
        status: status,
        position: position,
        fileIndex: fileIndex,
        timeline: timeline,
        error: error,
        availability: a.availability,
        stalled: a.stalled,
      ),
    );
  }

  /// The error of a download that stopped ([BookSource.watchAvailableFiles]
  /// failed) while the position needs a file it will not deliver.
  PlaybackError _sourceError(_ActiveBook a, Duration position) {
    final e = a.sourceFailure;
    final failure = e is BookSourceException
        ? e.failure
        : BookSourceFailure.missingFiles;
    final index = a.playable.clamp(0, a.book.files.length - 1);
    return PlaybackError(
      switch (failure) {
        BookSourceFailure.unknownBook => PlaybackErrorKind.unknownBook,
        BookSourceFailure.noFiles => PlaybackErrorKind.noFiles,
        BookSourceFailure.missingFiles => PlaybackErrorKind.missingFiles,
      },
      bookId: a.bookId,
      bookTitle: a.book.title,
      fileIndex: index,
      fileName: a.book.files[index].displayName,
      position: position,
      canRetry: failure == BookSourceFailure.missingFiles,
      message: e.toString(),
      downloadStop: e is BookSourceException ? e.downloadStop : null,
    );
  }

  // Waiting for downloads.

  /// Runs the stall clock exactly while [waiting] and not yet stalled.
  void _syncStall(_ActiveBook a, {required bool waiting}) {
    if (!waiting) {
      _cancelStall(a);
      a.stalled = false;
      return;
    }
    if (a.stalled || a.stallTimer != null) return;
    a.stallTimer = _clock.schedule(PlaybackLimits.waitingStallTimeout, () {
      a.stallTimer = null;
      if (!identical(_activeFor(a.generation), a)) return;
      a.stalled = true;
      // A running command reconciles when it ends.
      if (_current == null) _reconcile();
    });
  }

  void _cancelStall(_ActiveBook a) {
    a.stallTimer?.cancel();
    a.stallTimer = null;
  }

  /// Progress (or a new hold): not stalled, and the clock starts over at
  /// the next reconcile.
  void _restartStall(_ActiveBook a) {
    _cancelStall(a);
    a.stalled = false;
  }

  /// The watch of [a] reported: queue one availability command (later
  /// reports before it runs are read by it).
  void _onAvailability(_ActiveBook a, _AvailabilityWatch watch) {
    if (!identical(a.watch, watch) || !identical(_activeFor(a.generation), a)) {
      return;
    }
    // Any report, a changed set or not, is download progress.
    _restartStall(a);
    _queueAvailability(a);
  }

  void _queueAvailability(_ActiveBook a) {
    if (a.availabilityQueued || !identical(_activeFor(a.generation), a)) {
      return;
    }
    a.availabilityQueued = true;
    unawaited(_enqueue(_Kind.available, a.generation, () => _runAvailable(a)));
  }

  Future<void> _runAvailable(_ActiveBook a) async {
    a.availabilityQueued = false;
    final gen = a.generation;
    if (!identical(_activeFor(gen), a)) return;
    final watch = a.watch;
    final files = watch.files;
    if (files != null) {
      a.availability = FileAvailability(a.timeline.fileCount, files);
    }
    a.sourceFailure ??= watch.failure;
    await _applyAvailability(a, gen);
  }

  /// Hands newly complete files to the backend and resumes a wait whose
  /// file is now complete.
  Future<void> _applyAvailability(_ActiveBook a, int gen) async {
    if (a.playable > a.loaded) {
      await _growBackend(a, gen);
      if (_activeFor(gen) == null) return;
    }
    final held = a.held;
    if (held != null &&
        a.wantPlay &&
        a.sourceFailure == null &&
        !_needsHold(a, held)) {
      await _moveTo(a, held, gen, automatic: true);
      if (_activeFor(gen) == null) return;
    }
    _reconcile();
  }

  /// Gives the backend the [_ActiveBook.playable] leading files (or the
  /// new locations of the loaded ones when [relocate]). An
  /// [UpdatableAudioBackend] takes them while it plays. Another backend is
  /// reloaded at the current position, keeping the play intent, except
  /// while it plays and neither [force] (a seek is about to jump anyway) nor
  /// [relocate] (the old locations may go away) is set: then it plays on and
  /// grows at the end of its files.
  Future<void> _growBackend(
    _ActiveBook a,
    int gen, {
    bool force = false,
    bool relocate = false,
  }) async {
    final count = a.playable > a.loaded ? a.playable : a.loaded;
    if (count == 0 || (count == a.loaded && !relocate)) return;
    final sources = [
      for (var i = 0; i < count; i++) BackendSource(a.book.files[i].location),
    ];
    final backend = _backend;
    if (a.loaded == 0 || backend.status.phase == BackendPhase.idle) {
      final at = _backendTarget(a, count);
      _backendGeneration = gen;
      await backend.load(sources, index: at.index, position: at.offset);
    } else if (backend is UpdatableAudioBackend) {
      await backend.updateSources(sources);
    } else {
      final playing = backend.status.playing;
      if (playing && !force && !relocate) return;
      final at = _backendTarget(a, count);
      await backend.load(sources, index: at.index, position: at.offset);
      if (playing && _activeFor(gen) != null) await backend.play();
    }
    if (_activeFor(gen) == null) return;
    a.loaded = count;
  }

  /// Where a backend holding [count] files opens: the current position, or
  /// the end of its last file when the position is past them.
  FilePosition _backendTarget(_ActiveBook a, int count) {
    final position = _audioPosition(a);
    final t = a.timeline;
    if (_holdsAt(t, count, position)) {
      return FilePosition(count - 1, t.fileDuration(count - 1));
    }
    return t.toFilePosition(position);
  }

  Future<bool> _runReplaceSource(BookSource source, int gen) async {
    if (_disposed || gen != _generation) return false;
    final a = _activeFor(gen);
    if (a == null) {
      _source = source;
      return true;
    }
    final PlayableBook book;
    try {
      book = await source.open(a.bookId);
    } on Object {
      return false;
    }
    if (_activeFor(gen) == null || !_sameFiles(a.book, book)) return false;
    final watch = _AvailabilityWatch(source, a.bookId);
    await watch.first;
    final files = watch.files;
    final availability = files == null
        ? null
        : FileAvailability(book.files.length, files);
    if (_activeFor(gen) == null ||
        watch.failure != null ||
        availability == null ||
        availability.playableFiles < a.loaded) {
      unawaited(watch.cancel());
      return false;
    }
    _source = source;
    final old = a.watch;
    final timeline = _carryCorrections(a.timeline, a.book, book);
    a
      ..watch = watch
      ..book = book
      ..timeline = timeline
      ..availability = availability
      ..sourceFailure = null;
    unawaited(old.cancel());
    _restartStall(a);
    _timelineChanged = true;
    _setState(
      _state.copyWith(book: book, timeline: timeline, error: _state.error),
    );
    if (a.loaded > 0) {
      await _growBackend(a, gen, relocate: true);
      if (_activeFor(gen) == null) return true;
    }
    watch.attach(() => _onAvailability(a, watch));
    await _applyAvailability(a, gen);
    if (_activeFor(gen) != null) {
      unawaited(_saver.save(a.bookId, gen, SaveTrigger.seek));
    }
    return true;
  }

  /// Whether [next] holds the same files as [current]: same book and count,
  /// and stored lengths that agree where both are known.
  static bool _sameFiles(PlayableBook current, PlayableBook next) {
    if (current.id != next.id || current.files.length != next.files.length) {
      return false;
    }
    for (var i = 0; i < current.files.length; i++) {
      final x = current.files[i].duration;
      final y = next.files[i].duration;
      if (x > Duration.zero &&
          y > Duration.zero &&
          (x - y).abs() > PlaybackLimits.relocationDurationTolerance) {
        return false;
      }
    }
    return true;
  }

  /// The timeline of [next] with the decoded lengths [timeline] learnt for
  /// [previous] (where they differ from its stored ones).
  static BookTimeline _carryCorrections(
    BookTimeline timeline,
    PlayableBook previous,
    PlayableBook next,
  ) {
    var t = BookTimeline.fromBook(next);
    for (var i = 0; i < next.files.length; i++) {
      final learnt = timeline.fileDuration(i);
      if (learnt != previous.files[i].duration) {
        t = t.withCorrectedDuration(i, learnt);
      }
    }
    return t;
  }

  static BookSourceException _asSourceException(Object e, String bookId) =>
      e is BookSourceException
      ? e
      : BookSourceException(BookSourceFailure.missingFiles, bookId);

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

  /// The error of the active book's backend failure at book [position]. Retry
  /// is always offered; skip only for a file that is missing or cannot be
  /// decoded and has a later file.
  PlaybackError _backendError(_ActiveBook a, Duration position) {
    final e = _lastError;
    final index = e?.fileIndex ?? _backend.currentIndex;
    final files = a.book.files;
    final valid = index >= 0 && index < files.length;
    final kind = switch (e?.kind) {
      BackendErrorKind.fileMissing => PlaybackErrorKind.fileMissing,
      BackendErrorKind.decode => PlaybackErrorKind.decode,
      BackendErrorKind.interrupted => PlaybackErrorKind.interrupted,
      BackendErrorKind.unknown || null => PlaybackErrorKind.unknown,
    };
    final fileError =
        kind == PlaybackErrorKind.fileMissing ||
        kind == PlaybackErrorKind.decode;
    // A file that vanished because its download was cancelled while the book
    // played is that cancel, not a missing file: nothing to retry or skip.
    final failure = a.sourceFailure;
    final cancelled =
        kind == PlaybackErrorKind.fileMissing &&
        failure is BookSourceException &&
        failure.downloadStop == DownloadStop.cancelled;
    return PlaybackError(
      kind,
      bookId: a.bookId,
      bookTitle: a.book.title,
      fileIndex: index,
      fileName: valid ? files[index].displayName : null,
      position: position,
      canRetry: !cancelled,
      canSkip: !cancelled && fileError && valid && index < files.length - 1,
      message: e?.message,
      downloadStop: cancelled ? DownloadStop.cancelled : null,
    );
  }

  void _fail(
    PlaybackErrorKind kind, {
    int? fileIndex,
    String? fileName,
    Duration? position,
    bool canRetry = false,
    String? message,
  }) {
    final bookId = _state.bookId ?? '';
    final files = _state.book?.files ?? const <PlayableFile>[];
    final named =
        fileName ??
        (fileIndex != null && fileIndex >= 0 && fileIndex < files.length
            ? files[fileIndex].displayName
            : null);
    _setState(
      _state.copyWith(
        status: PlaybackStatus.error,
        error: PlaybackError(
          kind,
          bookId: bookId,
          bookTitle: _state.book?.title,
          fileIndex: fileIndex,
          fileName: named,
          position: position,
          canRetry: canRetry,
          message: message,
        ),
      ),
    );
  }

  static bool _audible(PlaybackStatus s) =>
      s == PlaybackStatus.playing || s == PlaybackStatus.buffering;

  void _setState(PlaybackState next) {
    if (_disposed || next == _state) return;
    final previous = _state;
    _state = next;
    _states.add(next);
    final a = _active;
    if (a == null || next.bookId != a.bookId) return;
    _saver.update(a.bookId, a.generation, next.position);
    // Waiting wants sound but plays none: for saving and smart rewind it
    // ends playing like a pause (the position is saved and the time sound
    // stopped recorded), without arming a rewind for the automatic resume.
    if (_audible(next.status)) {
      _saver.playing(a.bookId, a.generation, speed: next.speed);
    } else if (_audible(previous.status) && previous.bookId == next.bookId) {
      if (next.status == PlaybackStatus.paused) {
        // The clock, not the store, measures the pause in this session; the
        // saver stores the time for the next start.
        a
          ..pausedAt = _clock.now()
          ..rewindPending = true;
      } else if (next.status == PlaybackStatus.waiting) {
        a.pausedAt = _clock.now();
      }
      final trigger = switch (next.status) {
        PlaybackStatus.paused || PlaybackStatus.waiting => SaveTrigger.pause,
        PlaybackStatus.completed => SaveTrigger.endOfBook,
        _ => SaveTrigger.error,
      };
      unawaited(_saver.stop(a.bookId, a.generation, trigger));
      if (next.status == PlaybackStatus.completed) {
        unawaited(_onBookEnded(a));
      }
    }
  }

  /// The end of the last file was reached while playing: mark the book
  /// finished through the store (the library's mark-finished entry point),
  /// then, with auto-play on, start the queue head, else the book after it in
  /// the folder's display order. With auto-play off, or no next book, the
  /// engine stays in `completed`. Judgement call: a queue entry is taken off
  /// the queue when it starts, and a failed start leaves its error state.
  Future<void> _onBookEnded(_ActiveBook a) async {
    final gen = a.generation;
    a.finished = true;
    await _saver.write((s) => s.markFinished(a.bookId));
    if (_disposed || gen != _generation) return;
    var autoPlay = true;
    try {
      autoPlay = await _settings.autoPlayNext();
    } on Object {
      // Keep the default (on).
    }
    if (!autoPlay || _disposed || gen != _generation) return;
    String? next;
    while ((next = queue.takeNext()) == a.bookId) {}
    try {
      next ??= await _source.nextBookId(a.bookId);
    } on Object {
      return;
    }
    if (next == null || _disposed || gen != _generation) return;
    await load(next);
    await play();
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

  /// The backend's position was changed by somebody else (see
  /// [ExternallyMovedBackend]): follow it, also backwards, and save it.
  void _onExternalMove() {
    final moved = _activeFor(_generation);
    if (moved == null) return;
    _saver.moved(moved.bookId, moved.generation);
    _timelineChanged = true;
    if (!_acceptingEvents) return;
    _reconcile();
    final a = _active;
    if (a != null) {
      unawaited(_saver.save(a.bookId, a.generation, SaveTrigger.seek));
    }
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

  /// Runs before each periodic save: ticks may lag by one interval, so read
  /// the backend unless a command owns it right now.
  void _refreshForSave() {
    if (_current == null && _acceptingEvents) _reconcile();
  }
}

enum _Kind {
  load,
  unload,
  play,
  pause,
  seek,
  chapter,
  speed,
  volume,
  retry,
  skip,
  skipBy,
  available,
  wait,
  source,
}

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
  _ActiveBook(
    this.bookId,
    this.book,
    this.timeline,
    this.generation,
    this.watch,
    this.availability,
  );

  final String bookId;

  /// The opened book; replaced by `replaceSource` (same files, new
  /// locations).
  PlayableBook book;
  BookTimeline timeline;
  final int generation;

  /// The watch of the book's complete files on the engine's source.
  _AvailabilityWatch watch;

  /// The complete files as last reported.
  FileAvailability availability;

  /// How many leading files the backend holds.
  int loaded = 0;

  /// The position held while it needs a file that is not complete (or the
  /// player has none yet); null while the backend's position is the truth.
  Duration? held;

  /// Whether play is wanted while [held] (the `waiting` status).
  bool wantPlay = false;

  /// The error the availability stream ended with (the download stopped).
  Object? sourceFailure;

  /// Whether the current wait saw no report for the stall timeout.
  bool stalled = false;

  /// The one-shot stall clock of the current wait.
  Timer? stallTimer;

  /// Whether an availability command is queued.
  bool availabilityQueued = false;

  /// How many leading files are complete.
  int get playable => availability.playableFiles;

  /// The book's own speed; null while it follows the global default.
  PlaybackSpeed? ownSpeed;

  /// When playback last paused (read from the store at load); null if never.
  DateTime? pausedAt;

  /// Whether the next resume rewinds: set by a pause and at load, cleared by
  /// that resume or by a seek while paused.
  bool rewindPending = false;

  /// Whether the book is marked finished (from the store or by reaching the
  /// end); cleared by a replay or seek.
  bool finished = false;
}

/// One subscription to [BookSource.watchAvailableFiles]: [first] completes
/// with the first report (a set or an error), later reports go to the
/// callback given to [attach] (held until then).
final class _AvailabilityWatch {
  _AvailabilityWatch(BookSource source, String bookId) {
    _subscription = source
        .watchAvailableFiles(bookId)
        .listen(_onFiles, onError: _onError);
  }

  late final StreamSubscription<Set<int>> _subscription;
  final _first = Completer<void>();
  void Function()? _onChange;
  bool _pending = false;
  bool _cancelled = false;

  /// The complete files as last reported; null before the first report.
  Set<int>? files;

  /// The error the stream reported, if any (the first one counts).
  Object? failure;

  /// Completes with the first report, or when cancelled.
  Future<void> get first => _first.future;

  /// Delivers later reports to [onChange], including any made before.
  void attach(void Function() onChange) {
    if (_cancelled) return;
    _onChange = onChange;
    if (_pending) {
      _pending = false;
      onChange();
    }
  }

  void _onFiles(Set<int> next) {
    files = Set.of(next);
    _report();
  }

  void _onError(Object error) {
    failure ??= error;
    _report();
  }

  void _report() {
    if (_cancelled) return;
    if (!_first.isCompleted) {
      _first.complete();
      return;
    }
    final onChange = _onChange;
    if (onChange == null) {
      _pending = true;
    } else {
      onChange();
    }
  }

  /// Stops watching; nothing is reported afterwards. Idempotent.
  Future<void> cancel() {
    _cancelled = true;
    _onChange = null;
    if (!_first.isCompleted) _first.complete();
    return _subscription.cancel();
  }
}
