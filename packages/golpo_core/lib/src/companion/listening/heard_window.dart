/// What the device's speech recognition heard in one short window of audio:
/// the input of the search by listening.
library;

import 'speech_window_recogniser.dart' show RecognisedWord;

/// The recognised words of one window, in the order they were spoken.
final class HeardWindow {
  /// A window from [startMs] to [endMs].
  const HeardWindow({
    required this.words,
    required this.startMs,
    required this.endMs,
  });

  /// The words, in order. One may hold several ("well-known", "New York"): they
  /// are split the way the word index counts them. A confidence of 0 (what iOS
  /// gives for "not rated") or outside `(0, 1]` counts as unknown.
  final List<RecognisedWord> words;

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
