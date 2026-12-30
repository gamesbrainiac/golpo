/// The one question about a book that was begun before Golpo recorded what is
/// played (add-book-summaries design D16).
library;

import '../../library/progress_store.dart';
import '../companion/matching/audio_chapters.dart';
import 'played_audio.dart';

/// "Have you heard everything up to [chapter]?"
final class HeardBeforeQuestion {
  /// Creates the question.
  const HeardBeforeQuestion({
    required this.bookId,
    required this.upToMs,
    required this.chapter,
  });

  /// The book.
  final String bookId;

  /// The end of the audio that is asked about, in the book's own time.
  final int upToMs;

  /// The audio chapter [upToMs] is in; the last one at the end of the book,
  /// null when the lengths of the files are not known.
  final AudioChapter? chapter;

  @override
  String toString() => 'HeardBeforeQuestion($bookId, up to $upToMs ms)';
}

/// Knows whether to ask, and keeps the answer.
final class HeardBefore {
  /// Creates it over the listening history and the player's chapters.
  const HeardBefore({required this._progress, required this._audio});

  final ProgressStore _progress;
  final AudioChapterSource _audio;

  /// The question to ask about [bookId], or null when there is none: it was
  /// answered already, or the audio before the listener's place is known to
  /// be played.
  ///
  /// It is asked where a position is stored and audio before it is not known
  /// to be played; so after a restored older backup, and also when the
  /// listener jumped ahead in a new book. When they have gone on listening
  /// since, it reaches up to where that listening began. What is missing may
  /// be as short as a skip ([HeardRules.longestGapMs]) without a question.
  Future<HeardBeforeQuestion?> questionFor(String bookId) async {
    if (await _progress.heardBefore(bookId) != null) return null;
    final position = (await _progress.getProgress(bookId))?.positionMs ?? 0;
    var upToMs = position;
    for (final run in heardRuns(await _progress.playedSpans(bookId)).reversed) {
      if (run.startMs > upToMs) continue;
      if (upToMs - run.endMs > HeardRules.longestGapMs) break;
      upToMs = run.startMs;
    }
    if (upToMs <= HeardRules.longestGapMs) return null;
    final chapters = (await _audio.chaptersOf(bookId)).chapters;
    return HeardBeforeQuestion(
      bookId: bookId,
      upToMs: upToMs,
      chapter: chapters
          .where((c) => c.start != null && c.start!.inMilliseconds < upToMs)
          .lastOrNull,
    );
  }

  /// Stores the answer to [question]. After a yes the audio before
  /// [HeardBeforeQuestion.upToMs] counts as heard; after a no only what is
  /// recorded does. It is not asked again until "Reset progress".
  Future<void> answer(HeardBeforeQuestion question, {required bool heard}) =>
      _progress.answerHeardBefore(
        question.bookId,
        heard: heard,
        upToMs: question.upToMs,
      );
}
