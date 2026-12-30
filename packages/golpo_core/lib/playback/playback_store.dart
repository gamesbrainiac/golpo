/// What the engine needs from persistence.
library;

import '../src/summaries/played_audio.dart';

/// The saved playback state of a book.
final class SavedPlayback {
  /// Creates a saved state.
  const SavedPlayback({
    required this.bookId,
    this.positionMs = 0,
    this.finished = false,
    this.speed,
    this.lastPauseAt,
    this.lastPlayedAt,
  });

  /// The book.
  final String bookId;

  /// Position in milliseconds from the start of the book.
  final int positionMs;

  /// Whether the book is marked finished.
  final bool finished;

  /// Per-book speed; null means the global default applies.
  final double? speed;

  /// When playback last paused (input to smart rewind); null if never.
  ///
  /// The engine's `PositionSaver` also records it when playback starts and
  /// with every save while playing, so after a crash it is the time of the
  /// last save rather than a stale earlier pause.
  final DateTime? lastPauseAt;

  /// When the book was last played; null if never.
  final DateTime? lastPlayedAt;

  @override
  bool operator ==(Object other) =>
      other is SavedPlayback &&
      other.bookId == bookId &&
      other.positionMs == positionMs &&
      other.finished == finished &&
      other.speed == speed &&
      other.lastPauseAt == lastPauseAt &&
      other.lastPlayedAt == lastPlayedAt;

  @override
  int get hashCode => Object.hash(
    bookId,
    positionMs,
    finished,
    speed,
    lastPauseAt,
    lastPlayedAt,
  );

  @override
  String toString() => 'SavedPlayback($bookId, ${positionMs}ms)';
}

/// A write named a book that does not exist.
final class PlaybackStoreException implements Exception {
  /// Creates the exception for [bookId].
  const PlaybackStoreException(this.bookId, this.message);

  /// The book that was not found.
  final String bookId;

  /// Detail for logs.
  final String message;

  @override
  String toString() => 'PlaybackStoreException($bookId): $message';
}

/// Reads and writes the progress of books for the engine.
///
/// The global default speed is not here: it belongs to the playback settings
/// (task 1.5). Rules for every implementation:
///
/// - Writes for an unknown book throw [PlaybackStoreException]; [load] and
///   [lastPlayedBookId] never do.
/// - Positions are in milliseconds from the start of the book and are
///   clamped to 0..book duration.
/// - [savePosition] may be coalesced and need not be durable until [flush]
///   completes. Every other write is durable when its future completes and
///   also writes the pending position first, so writes never reorder.
/// - [load] sees pending positions.
abstract interface class PlaybackStore {
  /// The saved state of [bookId], or null when the book does not exist. A
  /// book never played reads as position 0, not finished, no speed.
  Future<SavedPlayback?> load(String bookId);

  /// Records [positionMs] for [bookId] and the audio [played] since earlier
  /// saves. A stretch may come again, also longer than before.
  Future<void> savePosition(
    String bookId,
    int positionMs, {
    List<PlayedSpan> played = const [],
  });

  /// Writes every pending position now.
  Future<void> flush();

  /// Marks [bookId] finished; the position moves to the end of the book. No
  /// change when already finished.
  Future<void> markFinished(String bookId);

  /// Clears the finished flag and restores the position held before finish.
  Future<void> markUnfinished(String bookId);

  /// Records that playback paused now, and flushes the position.
  Future<void> recordPause(String bookId);

  /// Records that [bookId] was played now.
  Future<void> recordPlayed(String bookId);

  /// Sets the per-book speed, or clears it with null. [ArgumentError] when
  /// outside 0.5 to 4.0.
  Future<void> setSpeed(String bookId, double? speed);

  /// The most recently played book that is not finished, or null.
  Future<String?> lastPlayedBookId();
}
