/// What the search by listening answers. "Unsure" is an ordinary answer: a
/// wrong place is worse than none.
library;

import '../position/chapter_estimate.dart';

/// Where a hit was, seen from the current estimate, nearest first. The farther
/// away, the more evidence the search asked for.
enum ListeningZone {
  /// Close to where the estimate says the audio is.
  nearEstimate,

  /// Elsewhere in the text chapter the audio chapter is matched to.
  matchedChapter,

  /// The text chapter before or after it (or, for a whole-book estimate, the
  /// rest of the estimated chapter).
  neighbourChapter,

  /// Anywhere else in the book.
  wholeBook,
}

/// The answer of `findByListening`.
sealed class ListeningResult {
  const ListeningResult();
}

/// The words were found at one place.
final class ListeningFound extends ListeningResult {
  /// A hit.
  const ListeningFound({
    required this.chapter,
    required this.block,
    required this.wordOffset,
    required this.bodyWordOffset,
    required this.audioMs,
    required this.confidence,
    required this.zone,
    required this.outsideMatchedChapter,
  });

  /// The text chapter's index in `WordIndex.chapters`.
  final int chapter;

  /// The block of that chapter's full block list.
  final int block;

  /// The counted word of the chapter, 1-based, that was narrated when
  /// [audioMs] was reached: the last heard word that is recognisably in the
  /// text. When the recogniser garbled the very last words, this is the word
  /// before them, with ITS time, so the pair is always a true one.
  final int wordOffset;

  /// The same word numbered over the text body, as a whole-book estimate
  /// counts it; null inside front or back matter.
  final int? bodyWordOffset;

  /// The audio time at which [wordOffset] ends, on the axis of
  /// `HeardWindow.startMs`.
  final int audioMs;

  /// How sure the search is, in `[0, 1]`: grows with the share of the words
  /// that agree and with the distance to the next best place.
  final double confidence;

  /// Where the hit was found.
  final ListeningZone zone;

  /// Whether the hit is in another text chapter than the one the audio chapter
  /// is matched to (also true when it is matched to none, false for a
  /// whole-book estimate). Such a hit cannot be a correction point of the
  /// audio chapter: the caller decides what to do.
  final bool outsideMatchedChapter;

  /// The word offset to store as a correction point of [estimate]'s audio
  /// chapter, or null when that estimate does not cover the hit.
  int? correctionWordFor(ChapterEstimate estimate) {
    if (estimate.storedBlock(chapter, block) < 0) return null;
    return estimate.body == null ? wordOffset : bodyWordOffset;
  }

  @override
  String toString() =>
      'ListeningFound(chapter $chapter, block $block, word $wordOffset at '
      '$audioMs ms, ${confidence.toStringAsFixed(2)}, ${zone.name})';
}

/// Why the search does not commit to a place.
enum ListeningUnsureReason {
  /// Too few words, or only words that say nothing about the place.
  tooFewWords,

  /// The words are at several places and the estimate does not decide.
  severalPlaces,

  /// A place looks similar, but too many words differ.
  tooLittleAgreement,
}

/// There may be a place, but not one to rely on.
final class ListeningUnsure extends ListeningResult {
  /// Unsure because of [reason].
  const ListeningUnsure(this.reason, {this.agreeing});

  /// Why.
  final ListeningUnsureReason reason;

  /// How many heard words agree at the best place, when there is one.
  final int? agreeing;

  @override
  String toString() => 'ListeningUnsure(${reason.name})';
}

/// Why there is no place at all.
enum ListeningNothingReason {
  /// The whole text was searched; nothing resembles the words.
  notInText,

  /// The caller cancelled the search.
  cancelled,

  /// A chapter could not be read, or is not the text the word index was
  /// built from.
  textUnreadable,
}

/// No place.
final class ListeningNothing extends ListeningResult {
  /// Nothing because of [reason].
  const ListeningNothing(this.reason, {this.cause});

  /// Why.
  final ListeningNothingReason reason;

  /// For [ListeningNothingReason.textUnreadable]: a fixed word or the name of
  /// an error, never what it was about.
  final String? cause;

  @override
  String toString() => 'ListeningNothing(${reason.name})';
}
