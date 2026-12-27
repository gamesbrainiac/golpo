/// What the device's speech recognition heard in one short window of audio:
/// the input of the search by listening.
library;

/// One recognised word (or a short piece of text: "well-known" and "New York"
/// are split the way the word index counts them).
final class HeardWord {
  /// A word, with its times inside the window when the recogniser gave them.
  const HeardWord(this.text, {this.startMs, this.endMs, this.confidence});

  /// The text as the recogniser wrote it, punctuation and case included.
  final String text;

  /// When the word starts, in ms after the start of the window; null when
  /// unknown.
  final int? startMs;

  /// When the word ends, in ms after the start of the window; null when
  /// unknown.
  final int? endMs;

  /// How sure the recogniser is, in `(0, 1]`. Null, zero (what iOS gives for
  /// "not rated") or anything outside means unknown.
  final double? confidence;

  /// Times only: what was heard never goes into a log.
  @override
  String toString() => 'HeardWord($startMs to $endMs ms)';
}

/// The recognised words of one window, in the order they were spoken.
final class HeardWindow {
  /// A window from [startMs] to [endMs].
  const HeardWindow({
    required this.words,
    required this.startMs,
    required this.endMs,
  });

  /// The words, in order.
  final List<HeardWord> words;

  /// Where the window starts and ends in the audio: media time (never wall
  /// clock time), relative to the audio chapter, the same positions
  /// `ChapterEstimate.at` takes (whole-book estimate: relative to the start
  /// of the audio).
  final int startMs;

  /// See [startMs].
  final int endMs;

  /// Counts and times only: what was heard never goes into a log.
  @override
  String toString() =>
      'HeardWindow(${words.length} words, $startMs to $endMs ms)';
}
