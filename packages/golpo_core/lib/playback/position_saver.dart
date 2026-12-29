/// Position persistence for the playback engine.
library;

import 'dart:async';
import 'dart:collection';

import '../src/summaries/played_audio.dart';
import 'clock.dart';
import 'playback_store.dart';
import 'played_tracker.dart';

/// Why a save was asked for.
enum SaveTrigger {
  /// The cadence timer while playing.
  periodic,

  /// The user (or an interruption) paused.
  pause,

  /// A seek landed (including a smart rewind).
  seek,

  /// A chapter jump landed.
  chapterChange,

  /// The speed changed while playing (the cadence restarts).
  speedChange,

  /// Another book is being loaded.
  bookSwitch,

  /// The book is being unloaded (for example before it is deleted).
  unload,

  /// Playback reached the end of the book.
  endOfBook,

  /// Playback stopped with an error.
  error,

  /// The app moved to the background.
  appPaused,

  /// The app is about to be destroyed.
  appDetached,

  /// The engine is being disposed.
  dispose;

  /// Whether this comes from the app lifecycle, after which a kill is
  /// likely.
  bool get isLifecycle => this == appPaused || this == appDetached;
}

/// Owns every position write of the playback engine.
///
/// The engine opens a session per loaded book ([begin]), reports every
/// position it shows ([update]) and the play state ([playing], [stop]), asks
/// for saves on events ([save]) and closes the session when the book is left
/// ([end]). Each call names the book id and the engine generation it belongs
/// to; calls for anything but the open session are ignored, so a late event
/// of a previous book can never write.
///
/// **Cadence.** While playing, a save runs every [interval] of audio or of
/// wall time, whichever comes first: the timer period is
/// `interval / max(1, speed)` of wall time ([periodFor]). So at 2× it saves
/// every 2.5 s of wall time (5 s of audio), and at 0.5× every 5 s of wall
/// time (2.5 s of audio). The spec asks for "at least every 5 seconds while
/// playing" and its scenario counts "5 seconds of audio"; this period
/// satisfies both readings, and bounds the audio lost by a crash to
/// [interval] at any speed. A speed change while playing saves at once and
/// restarts the timer, so the change can never stretch the gap between two
/// saves beyond the bound.
///
/// **Event saves.** [save] (and [stop], [end]) write the newest reported
/// position at once: pause, seek, chapter change, speed change, book switch,
/// end of book, error and app lifecycle signals. A save whose position equals
/// the last one written is skipped ("no write when nothing changed"); a pause
/// still records its time.
///
/// **Durability.** Every save is followed by `PlaybackStore.flush` on the
/// same write queue, and the future returned by [save], [stop], [end] and
/// [flush] completes only after that flush completed. The library's progress
/// store debounces positions by 2 s; without the flush a kill inside that
/// window would lose the save.
///
/// **Crash marker** (input to smart rewind). `PlaybackStore.recordPause`
/// stores the time of the last pause, which the engine reads at load to size
/// the smart rewind. If the process dies while playing, that time would be
/// stale (the pause before this listening session) and the next resume would
/// rewind by the whole time since then. So the saver also records it while
/// playing: when playback starts and with every save that writes while
/// playing (and every lifecycle save). The stored time therefore always means
/// "the stored position was last known to match the audio at this moment".
/// After a crash the next resume measures the pause from the last save: at
/// least the real downtime (never under-rewinds) and at most one cadence
/// period more (the same bound as the lost audio).
///
/// **Played audio.** Each position write also carries the audio played since
/// the book was opened that is not stored yet ([PlayedTracker]), so recording
/// it needs no timer and no write of its own. A crash loses of it what it
/// loses of the position.
///
/// Writes run one at a time in order; consecutive position writes of a book
/// that are still queued are coalesced into the newest. Store failures are
/// swallowed (a lost write must not stop playback); a failed position write
/// is retried by the next save.
final class PositionSaver {
  /// Creates a saver writing through [store], timing with [clock].
  ///
  /// [refresh] runs before each periodic save so the engine can report the
  /// freshest position (backend events may lag the cadence).
  PositionSaver({
    required this._store,
    required this._clock,
    this.interval = const Duration(seconds: 5),
    this._refresh,
  }) {
    if (interval <= Duration.zero) {
      throw ArgumentError.value(interval, 'interval', 'must be positive');
    }
  }

  /// At most this much audio (and wall time) passes between saves while
  /// playing.
  final Duration interval;

  final PlaybackStore _store;
  final Clock _clock;
  final void Function()? _refresh;

  String? _bookId;
  int? _generation;
  Duration _latest = Duration.zero;

  /// The position (ms) last queued or written for the open session; null
  /// when unknown (after a failed write), so the next save writes.
  int? _lastSavedMs;
  bool _playing = false;
  double _speed = 1;
  PlayedTracker _played = PlayedTracker();
  Timer? _timer;

  final _queue = ListQueue<_Write>();
  bool _draining = false;

  /// Whether something was queued since the last flush was queued.
  bool _dirty = false;
  Future<void> _lastFlush = Future.value();

  bool _disposed = false;
  Future<void>? _disposing;

  /// The wall-clock timer period at [speed] for [interval]: the interval
  /// divided by the speed, but never longer than the interval itself.
  static Duration periodFor(Duration interval, double speed) {
    final s = speed < 1 ? 1.0 : speed;
    return Duration(microseconds: (interval.inMicroseconds / s).floor());
  }

  /// The book of the open session, or null.
  String? get bookId => _bookId;

  /// Whether the cadence timer runs.
  bool get isPlaying => _playing;

  /// Whether [bookId] at [generation] is the open session.
  bool isCurrent(String bookId, int generation) =>
      !_disposed && _generation == generation && _bookId == bookId;

  /// Opens the session of [bookId] for engine [generation], whose stored
  /// position is [stored] (nothing is written for it). An open session is
  /// closed without saving; the engine calls [end] first.
  void begin(String bookId, int generation, Duration stored) {
    if (_disposed) return;
    _cancelTimer();
    _playing = false;
    _bookId = bookId;
    _generation = generation;
    _latest = stored;
    _lastSavedMs = stored.inMilliseconds;
    _played = PlayedTracker();
  }

  /// Reports the newest [position] of [bookId] at [generation]. Ignored for
  /// anything but the open session.
  void update(String bookId, int generation, Duration position) {
    if (!isCurrent(bookId, generation)) return;
    _latest = position;
    if (_playing) _played.at(position, _clock.now(), speed: _speed);
  }

  /// Reports that the position of [bookId] at [generation] is about to change
  /// by a jump and not by playing: the audio between is not heard.
  void moved(String bookId, int generation) {
    if (isCurrent(bookId, generation)) _played.stop();
  }

  /// Reports that the book plays at [speed]. Starts the cadence (and records
  /// the crash marker) when playback starts; a different speed while playing
  /// saves now and restarts the cadence.
  void playing(String bookId, int generation, {required double speed}) {
    if (!isCurrent(bookId, generation)) return;
    if (!_playing) {
      _playing = true;
      _speed = speed;
      _played.at(_latest, _clock.now(), speed: speed);
      _add(_Write.other(bookId, (s) => s.recordPause(bookId)));
      _startTimer();
      return;
    }
    if (speed == _speed) return;
    _speed = speed;
    _cancelTimer();
    unawaited(save(bookId, generation, SaveTrigger.speedChange));
    _startTimer();
  }

  /// Reports that playback stopped for [trigger] (pause, end of book or
  /// error): stops the cadence and saves. A [SaveTrigger.pause] that ends
  /// playing also records the pause time. Without playing it is a plain
  /// [save].
  Future<void> stop(String bookId, int generation, SaveTrigger trigger) {
    if (!isCurrent(bookId, generation)) return Future.value();
    if (!_playing) return save(bookId, generation, trigger);
    _playing = false;
    _played.stop();
    _cancelTimer();
    _queuePosition();
    if (trigger == SaveTrigger.pause) {
      _add(_Write.other(bookId, (s) => s.recordPause(bookId)));
    }
    return flush();
  }

  /// Saves the newest position now for [trigger] and flushes the store; the
  /// future completes when the position is durable. Ignored (completing at
  /// once) for anything but the open session.
  ///
  /// A periodic save that would write an unchanged position does nothing.
  /// While playing the crash marker is recorded with every save that writes,
  /// and with every lifecycle save.
  Future<void> save(String bookId, int generation, SaveTrigger trigger) {
    if (!isCurrent(bookId, generation)) return Future.value();
    final wrote = _queuePosition();
    if (_playing && (wrote || trigger.isLifecycle)) {
      _add(_Write.other(bookId, (s) => s.recordPause(bookId)));
    }
    if (!wrote && trigger == SaveTrigger.periodic) return _lastFlush;
    return flush();
  }

  /// Closes the session of [bookId] at [generation] for [trigger] (book
  /// switch or dispose): stops the cadence, saves the newest position, records
  /// a pause when it was playing and flushes. Later calls for this session are
  /// ignored.
  Future<void> end(String bookId, int generation, SaveTrigger trigger) {
    if (!isCurrent(bookId, generation)) return Future.value();
    final wasPlaying = _playing;
    _playing = false;
    _played.stop();
    _cancelTimer();
    _queuePosition();
    if (wasPlaying) _add(_Write.other(bookId, (s) => s.recordPause(bookId)));
    _bookId = null;
    _generation = null;
    return flush();
  }

  /// Runs [write] on the write queue, after the writes queued before it, so
  /// other progress writes (speed, played time) never reorder with
  /// positions. Failures are swallowed.
  Future<void> write(Future<void> Function(PlaybackStore store) write) {
    if (_disposed) return Future.value();
    return _add(_Write.other(null, write));
  }

  /// Flushes the store after every queued write. The future completes when
  /// that flush completed (or failed), so everything saved before the call is
  /// durable. When nothing was queued since the last flush, returns that
  /// flush.
  Future<void> flush() {
    if (!_dirty) return _lastFlush;
    _dirty = false;
    return _lastFlush = _add(_Write.flush(), dirties: false);
  }

  /// Stops the cadence, closes any session without a further save (the
  /// engine ends it first) and flushes the store. Idempotent; afterwards
  /// every call is ignored.
  Future<void> dispose() => _disposing ??= _runDispose();

  Future<void> _runDispose() async {
    _cancelTimer();
    _playing = false;
    _bookId = null;
    _generation = null;
    final flushed = _add(_Write.flush(), dirties: false);
    _dirty = false;
    _lastFlush = flushed;
    _disposed = true;
    await flushed;
  }

  /// Queues the newest position when it differs from the last one saved;
  /// returns whether it did.
  bool _queuePosition() {
    final bookId = _bookId;
    if (bookId == null) return false;
    final ms = _latest.inMilliseconds;
    if (ms == _lastSavedMs) return false;
    _lastSavedMs = ms;
    // A position write of this book that has not started yet takes the
    // newest value instead of queueing another one. A flush is always queued
    // behind it (every save ends with one), so it still becomes durable.
    for (final queued in _queue) {
      if (queued.bookId == bookId && queued.positionMs != null) {
        queued
          ..positionMs = ms
          // An earlier session of the same book may still wait to be written.
          ..played = identical(queued.tracker, _played)
              ? _played.unsaved
              : [...queued.played, ..._played.unsaved];
        return true;
      }
    }
    _add(_Write.position(bookId, ms, _generation!, _played));
    return true;
  }

  Future<void> _add(_Write write, {bool dirties = true}) {
    _queue.add(write);
    if (dirties) _dirty = true;
    if (!_draining) {
      _draining = true;
      unawaited(_drain());
    }
    return write.done.future;
  }

  Future<void> _drain() async {
    while (_queue.isNotEmpty) {
      final write = _queue.removeFirst();
      try {
        await write.run(_store);
        write.tracker?.saved(write.played);
      } on Object {
        // A lost write must not stop playback. A failed position is written
        // again by the next save of the same session.
        if (write.positionMs != null && write.generation == _generation) {
          _lastSavedMs = null;
        }
      } finally {
        write.done.complete();
      }
    }
    _draining = false;
  }

  void _startTimer() {
    if (_timer != null) return;
    final bookId = _bookId!;
    final generation = _generation!;
    _timer = _clock.scheduleRepeating(periodFor(interval, _speed), () {
      if (!isCurrent(bookId, generation) || !_playing) return;
      _refresh?.call();
      // The refresh may have stopped playback or ended the session.
      if (!isCurrent(bookId, generation) || !_playing) return;
      unawaited(save(bookId, generation, SaveTrigger.periodic));
    });
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }
}

/// One queued store write.
final class _Write {
  _Write.position(
    this.bookId,
    int this.positionMs,
    int this.generation,
    PlayedTracker this.tracker,
  ) : played = tracker.unsaved,
      _run = null;

  _Write.other(this.bookId, Future<void> Function(PlaybackStore) run)
    : _run = run,
      positionMs = null,
      played = const [],
      tracker = null,
      generation = null;

  _Write.flush()
    : bookId = null,
      positionMs = null,
      played = const [],
      tracker = null,
      generation = null,
      _run = _flush;

  static Future<void> _flush(PlaybackStore s) => s.flush();

  /// The book written, fixed when queued; null for a flush.
  final String? bookId;

  /// The position to write (updated while queued); null for other writes.
  int? positionMs;

  /// The played audio a position write carries (updated while queued), and
  /// where it is from.
  List<PlayedSpan> played;
  final PlayedTracker? tracker;

  /// The session generation of a position write.
  final int? generation;

  final Future<void> Function(PlaybackStore)? _run;
  final done = Completer<void>();

  Future<void> run(PlaybackStore store) {
    final ms = positionMs;
    if (ms != null) return store.savePosition(bookId!, ms, played: played);
    return _run!(store);
  }
}
