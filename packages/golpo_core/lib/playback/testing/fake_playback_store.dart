/// An in-memory [PlaybackStore] for tests.
library;

import '../../src/summaries/played_audio.dart';
import '../clock.dart';
import '../playback_store.dart';

/// Keeps progress in memory. Books are known by id with a duration, and
/// follow the same rules as the real adapter (see [PlaybackStore]).
///
/// With [deferPositions] the store behaves like the debounced library store:
/// a saved position is pending (visible to [load]) and becomes durable only
/// at [flush] or at another write of the book. [afterCrash] then shows what a
/// restarted process would read.
final class FakePlaybackStore implements PlaybackStore {
  /// Creates a store that knows the books in [bookDurationsMs] (id to
  /// duration in milliseconds). Times come from [clock].
  FakePlaybackStore(
    this.clock,
    Map<String, int> bookDurationsMs, {
    this.deferPositions = false,
  }) : _durations = Map.of(bookDurationsMs);

  /// Whether positions stay pending until a flush (see the class doc).
  final bool deferPositions;

  /// When set, [flush] awaits it before making pending positions durable,
  /// so tests can hold a flush.
  Future<void> Function()? flushGate;

  final Map<String, int> _pending = {};
  final Map<String, List<PlayedSpan>> _pendingPlayed = {};
  final Map<String, List<PlayedSpan>> _played = {};

  /// The played audio of [bookId] that would survive a crash.
  List<PlayedSpan> playedOf(String bookId) => _played[bookId] ?? const [];

  /// The durable positions in milliseconds (what survives a crash).
  Map<String, int> get durablePositions => {
    for (final e in _saved.entries) e.key: e.value.positionMs,
  };

  /// A new store holding only what was durable here, as a restarted process
  /// sees it after a crash. This store is left as it was (a crashed process
  /// may still write to it; nobody reads it).
  FakePlaybackStore afterCrash() {
    final next = FakePlaybackStore(
      clock,
      _durations,
      deferPositions: deferPositions,
    );
    next._saved.addAll(_saved);
    next._played.addAll(_played);
    next._beforeFinish.addAll(_beforeFinish);
    next._playedSeq.addAll(_playedSeq);
    next._seq = _seq;
    return next;
  }

  void _settle(String bookId) {
    final ms = _pending.remove(bookId);
    if (ms != null) _put(_with(_get(bookId), positionMs: ms));
    final played = _pendingPlayed.remove(bookId);
    if (played != null) {
      _played[bookId] = joinPlayed([...playedOf(bookId), ...played]);
    }
  }

  /// Source of the pause and played times.
  final Clock clock;

  final Map<String, int> _durations;
  final Map<String, SavedPlayback> _saved = {};
  final Map<String, int> _beforeFinish = {};
  final Map<String, int> _playedSeq = {};
  int _seq = 0;

  /// How many times [flush] was called.
  int flushCount = 0;

  /// Every `savePosition` call as (book id, milliseconds), in order.
  final List<(String, int)> positionWrites = [];

  SavedPlayback _get(String id) {
    if (!_durations.containsKey(id)) {
      throw PlaybackStoreException(id, 'No book with id $id.');
    }
    return _saved[id] ?? SavedPlayback(bookId: id);
  }

  void _put(SavedPlayback s) => _saved[s.bookId] = s;

  SavedPlayback _with(
    SavedPlayback s, {
    int? positionMs,
    bool? finished,
    DateTime? lastPauseAt,
    DateTime? lastPlayedAt,
  }) => SavedPlayback(
    bookId: s.bookId,
    positionMs: positionMs ?? s.positionMs,
    finished: finished ?? s.finished,
    speed: s.speed,
    lastPauseAt: lastPauseAt ?? s.lastPauseAt,
    lastPlayedAt: lastPlayedAt ?? s.lastPlayedAt,
  );

  @override
  Future<SavedPlayback?> load(String bookId) async {
    if (!_durations.containsKey(bookId)) return null;
    final s = _get(bookId);
    final pending = _pending[bookId];
    return pending == null ? s : _with(s, positionMs: pending);
  }

  @override
  Future<void> savePosition(
    String bookId,
    int positionMs, {
    List<PlayedSpan> played = const [],
  }) async {
    _get(bookId);
    positionWrites.add((bookId, positionMs));
    final ms = positionMs.clamp(0, _durations[bookId]!);
    _pending[bookId] = ms;
    _pendingPlayed[bookId] = [...?_pendingPlayed[bookId], ...played];
    if (!deferPositions) _settle(bookId);
  }

  @override
  Future<void> flush() async {
    flushCount++;
    final gate = flushGate;
    if (gate != null) await gate();
    for (final id in [..._pending.keys]) {
      _settle(id);
    }
  }

  @override
  Future<void> markFinished(String bookId) async {
    _get(bookId);
    _settle(bookId);
    final s = _get(bookId);
    if (s.finished) return;
    _beforeFinish[bookId] = s.positionMs;
    _put(_with(s, finished: true, positionMs: _durations[bookId]));
  }

  @override
  Future<void> markUnfinished(String bookId) async {
    _get(bookId);
    _settle(bookId);
    final s = _get(bookId);
    if (!s.finished) return;
    _put(
      _with(s, finished: false, positionMs: _beforeFinish.remove(bookId) ?? 0),
    );
  }

  @override
  Future<void> recordPause(String bookId) async {
    _get(bookId);
    _settle(bookId);
    _put(_with(_get(bookId), lastPauseAt: clock.now()));
  }

  @override
  Future<void> recordPlayed(String bookId) async {
    _get(bookId);
    _settle(bookId);
    _put(_with(_get(bookId), lastPlayedAt: clock.now()));
    _playedSeq[bookId] = _seq++;
  }

  @override
  Future<void> setSpeed(String bookId, double? speed) async {
    _get(bookId);
    _settle(bookId);
    final s = _get(bookId);
    if (speed != null && !(speed >= 0.5 && speed <= 4.0)) {
      throw ArgumentError.value(speed, 'speed', 'must be 0.5 to 4.0');
    }
    _put(
      SavedPlayback(
        bookId: bookId,
        positionMs: s.positionMs,
        finished: s.finished,
        speed: speed,
        lastPauseAt: s.lastPauseAt,
        lastPlayedAt: s.lastPlayedAt,
      ),
    );
  }

  @override
  Future<String?> lastPlayedBookId() async {
    String? best;
    for (final e in _playedSeq.entries) {
      if (_saved[e.key]?.finished ?? false) continue;
      if (best == null || e.value > _playedSeq[best]!) best = e.key;
    }
    return best;
  }
}
