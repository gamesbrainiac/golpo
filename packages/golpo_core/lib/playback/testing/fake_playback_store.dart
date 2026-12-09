/// An in-memory [PlaybackStore] for tests.
library;

import '../clock.dart';
import '../playback_store.dart';

/// Keeps progress in memory. Books are known by id with a duration, and
/// follow the same rules as the real adapter (see [PlaybackStore]).
final class FakePlaybackStore implements PlaybackStore {
  /// Creates a store that knows the books in [bookDurationsMs] (id to
  /// duration in milliseconds). Times come from [clock].
  FakePlaybackStore(this.clock, Map<String, int> bookDurationsMs)
    : _durations = Map.of(bookDurationsMs);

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
  Future<SavedPlayback?> load(String bookId) async =>
      _durations.containsKey(bookId) ? _get(bookId) : null;

  @override
  Future<void> savePosition(String bookId, int positionMs) async {
    final s = _get(bookId);
    positionWrites.add((bookId, positionMs));
    _put(_with(s, positionMs: positionMs.clamp(0, _durations[bookId]!)));
  }

  @override
  Future<void> flush() async => flushCount++;

  @override
  Future<void> markFinished(String bookId) async {
    final s = _get(bookId);
    if (s.finished) return;
    _beforeFinish[bookId] = s.positionMs;
    _put(_with(s, finished: true, positionMs: _durations[bookId]));
  }

  @override
  Future<void> markUnfinished(String bookId) async {
    final s = _get(bookId);
    if (!s.finished) return;
    _put(
      _with(s, finished: false, positionMs: _beforeFinish.remove(bookId) ?? 0),
    );
  }

  @override
  Future<void> recordPause(String bookId) async =>
      _put(_with(_get(bookId), lastPauseAt: clock.now()));

  @override
  Future<void> recordPlayed(String bookId) async {
    _put(_with(_get(bookId), lastPlayedAt: clock.now()));
    _playedSeq[bookId] = _seq++;
  }

  @override
  Future<void> setSpeed(String bookId, double? speed) async {
    final s = _get(bookId);
    if (speed != null && (speed < 0.5 || speed > 4.0)) {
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
