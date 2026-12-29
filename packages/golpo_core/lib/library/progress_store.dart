/// Progress storage for books: position, finished state, pause time,
/// per-book speed and last played time.
library;

import '../src/summaries/played_audio.dart';
import 'models.dart';

/// Lowest per-book playback speed accepted.
const double minBookSpeed = 0.5;

/// Highest per-book playback speed accepted.
const double maxBookSpeed = 4.0;

/// The stored playback state of one book.
final class BookProgress {
  const BookProgress({
    required this.bookId,
    this.positionMs = 0,
    this.finished = false,
    this.positionBeforeFinishMs,
    this.lastPauseAt,
    this.speed,
    this.lastPlayedAt,
  });

  /// The book this belongs to.
  final String bookId;

  /// Position in milliseconds from the start of the book, within the book's
  /// duration.
  final int positionMs;

  /// Whether the book is marked finished.
  final bool finished;

  /// The position kept when the book was marked finished, so unfinishing can
  /// restore it. Null while the book is not finished.
  final int? positionBeforeFinishMs;

  /// When playback last paused (input to smart rewind); null if never.
  final DateTime? lastPauseAt;

  /// Per-book speed; null means use the global default.
  final double? speed;

  /// When the book was last played; null if never.
  final DateTime? lastPlayedAt;

  /// Progress as a fraction of [durationMs], 0 to 1; 0 when the duration is
  /// unknown.
  double fraction(int durationMs) =>
      durationMs <= 0 ? 0 : (positionMs / durationMs).clamp(0.0, 1.0);

  @override
  bool operator ==(Object other) =>
      other is BookProgress &&
      other.bookId == bookId &&
      other.positionMs == positionMs &&
      other.finished == finished &&
      other.positionBeforeFinishMs == positionBeforeFinishMs &&
      other.lastPauseAt == lastPauseAt &&
      other.speed == speed &&
      other.lastPlayedAt == lastPlayedAt;

  @override
  int get hashCode => Object.hash(
    bookId,
    positionMs,
    finished,
    positionBeforeFinishMs,
    lastPauseAt,
    speed,
    lastPlayedAt,
  );

  @override
  String toString() =>
      'BookProgress($bookId, ${positionMs}ms, finished: $finished)';
}

/// Reads and writes [BookProgress], and with it what was really played of a
/// book ([PlayedAudio]).
///
/// Position updates are coalesced (see implementations); every other write is
/// immediate and also flushes the book's pending position first, so writes
/// never reorder.
abstract interface class ProgressStore implements PlayedAudio {
  /// The progress of [bookId], or null when no such book exists. A book that
  /// was never played reads as a default (position 0). A pending unwritten
  /// position is included, and the position is clamped to the current book
  /// duration.
  Future<BookProgress?> getProgress(String bookId);

  /// Emits the stored progress of [bookId] whenever it changes (only written
  /// values, not pending ones); null when the book does not exist.
  Stream<BookProgress?> watchProgress(String bookId);

  /// Records [positionMs] for [bookId], clamped to 0..duration, and the
  /// audio [played] on the way there. The write is debounced; call [flush] to
  /// force it. Stretches that touch stored ones are joined with them, so
  /// giving one again, or giving it longer, is fine.
  Future<void> setPosition(
    String bookId,
    int positionMs, {
    List<PlayedSpan> played = const [],
  });

  /// Writes every pending position now (pause, book switch, backgrounding).
  Future<void> flush();

  /// Marks [bookId] finished, remembering the position before finish and
  /// moving the position to the end. No change if already finished.
  Future<void> markFinished(String bookId);

  /// Clears the finished flag and restores the position before finish.
  Future<void> markUnfinished(String bookId);

  /// Resets [bookId] to "not started" in one transaction: position 0, not
  /// finished, no position before finish, no last-played or last-pause time
  /// (so the book is no longer the one to continue and reads as never
  /// played), and nothing played ([playedSpans]) or answered
  /// ([heardBefore]). The per-book speed and the book's bookmarks are kept. Pending
  /// positions are flushed first, then overwritten.
  Future<void> resetProgress(String bookId);

  /// The listener's answer to "Have you heard everything up to here?" about a
  /// book begun before Golpo recorded what is played, or null when they were
  /// not asked. Ask through `HeardBefore`, which knows when.
  Future<bool?> heardBefore(String bookId);

  /// Stores that answer; when [heard], the audio before [upToMs] counts as
  /// played. The first answer stays: another one changes nothing, nor does
  /// one for a book that is gone.
  Future<void> answerHeardBefore(
    String bookId, {
    required bool heard,
    required int upToMs,
  });

  /// Records that playback paused now (also flushes the position).
  Future<void> recordPause(String bookId);

  /// Records that [bookId] was played now.
  Future<void> recordPlayed(String bookId);

  /// Sets the per-book speed, or clears it with null. Throws a
  /// [LibraryException] of kind `invalidSpeed` outside
  /// [minBookSpeed]..[maxBookSpeed].
  Future<void> setSpeed(String bookId, double? speed);

  /// The most recently played book that is not finished, or null.
  Future<LibraryBook?> lastPlayedBook();

  /// [lastPlayedBook] as it changes: emits the current answer, then again
  /// whenever a play, a finish or a deletion changes it (the library's
  /// highlighted book). The same answer can arrive again (any progress
  /// write re-runs the query); a listener that cares compares.
  Stream<LibraryBook?> watchLastPlayedBook();
}
