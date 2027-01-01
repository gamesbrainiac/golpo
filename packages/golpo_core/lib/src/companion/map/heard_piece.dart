/// What a recogniser wrote down for a piece of an audio file.
library;

/// A word with its time in the audio file.
final class HeardWord {
  /// [text] was spoken from [startMs] to [endMs].
  const HeardWord(this.text, this.startMs, this.endMs);

  /// As the recogniser wrote it. May hold several words ("well-known"): they
  /// are split as the word index counts them and share the time by length.
  final String text;

  /// Media time in the audio file, in ms.
  final int startMs;

  /// See [startMs].
  final int endMs;

  /// Leaves the word out, so that it cannot reach a log by accident.
  @override
  String toString() => 'HeardWord($startMs to $endMs)';
}

/// The words heard in one stretch of an audio file.
final class HeardPiece {
  /// Everything from [fromMs] to [toMs] of audio file [file] was listened to,
  /// and [words] is all that was heard there, in order.
  const HeardPiece({
    required this.file,
    required this.fromMs,
    required this.toMs,
    required this.words,
  });

  /// The number of the audio file in the order of the book, from 0.
  final int file;

  /// Where the piece starts. A piece that starts exactly where another ends
  /// continues it.
  final int fromMs;

  /// Where it ends (not included).
  final int toMs;

  /// The words, in the order they were spoken.
  final List<HeardWord> words;

  /// Counts and times only: what was heard never goes into a log.
  @override
  String toString() =>
      'HeardPiece($file, $fromMs to $toMs ms, ${words.length} words)';
}
