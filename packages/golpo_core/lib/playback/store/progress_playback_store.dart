/// [PlaybackStore] over the library's [ProgressStore].
library;

import '../../library/library_repository.dart';
import '../../library/progress_store.dart';
import '../../src/summaries/played_audio.dart';
import '../playback_store.dart';

/// Adapts a [ProgressStore] to the [PlaybackStore] the engine depends on.
final class ProgressPlaybackStore implements PlaybackStore {
  /// Creates the adapter over [progress].
  const ProgressPlaybackStore(this.progress);

  /// The underlying store.
  final ProgressStore progress;

  @override
  Future<SavedPlayback?> load(String bookId) async {
    final p = await progress.getProgress(bookId);
    if (p == null) return null;
    return SavedPlayback(
      bookId: p.bookId,
      positionMs: p.positionMs,
      finished: p.finished,
      speed: p.speed,
      lastPauseAt: p.lastPauseAt,
      lastPlayedAt: p.lastPlayedAt,
    );
  }

  @override
  Future<void> savePosition(
    String bookId,
    int positionMs, {
    List<PlayedSpan> played = const [],
  }) async {
    // The progress store coalesces positions without checking the book.
    if (await progress.getProgress(bookId) == null) {
      throw PlaybackStoreException(bookId, 'No book with id $bookId.');
    }
    await progress.setPosition(bookId, positionMs, played: played);
  }

  @override
  Future<void> flush() => progress.flush();

  @override
  Future<void> markFinished(String bookId) =>
      _guard(bookId, () => progress.markFinished(bookId));

  @override
  Future<void> markUnfinished(String bookId) =>
      _guard(bookId, () => progress.markUnfinished(bookId));

  @override
  Future<void> recordPause(String bookId) =>
      _guard(bookId, () => progress.recordPause(bookId));

  @override
  Future<void> recordPlayed(String bookId) =>
      _guard(bookId, () => progress.recordPlayed(bookId));

  @override
  Future<void> setSpeed(String bookId, double? speed) async {
    // Written so that NaN is rejected too.
    if (speed != null && !(speed >= minBookSpeed && speed <= maxBookSpeed)) {
      throw ArgumentError.value(
        speed,
        'speed',
        'must be between $minBookSpeed and $maxBookSpeed',
      );
    }
    // The progress store does not flush before a speed change; the engine's
    // contract wants every write other than a position to write the pending
    // position first.
    await _guard(bookId, () async {
      await progress.flush();
      await progress.setSpeed(bookId, speed);
    });
  }

  @override
  Future<String?> lastPlayedBookId() async =>
      (await progress.lastPlayedBook())?.id;

  Future<void> _guard(String bookId, Future<void> Function() write) async {
    try {
      await write();
    } on LibraryException catch (e) {
      if (e.kind == LibraryErrorKind.notFound) {
        throw PlaybackStoreException(bookId, e.message);
      }
      rethrow;
    }
  }
}
