/// The port through which Golpo gets every word of a recording with its time (change follow-the-audio, design D1). The device's
/// own recogniser for a few seconds is another port, `SpeechWindowRecogniser`.
library;

import 'dart:typed_data';

/// Turns the sound of an audiobook into words with times, on the device.
///
/// Every method that can fail throws a [HearingFailure] and nothing else.
abstract interface class WordRecogniser {
  /// Whether this device has the recogniser at all. Where it has none (an Android device without arm64), [open] fails with
  /// [HearingFailureKind.unsupported].
  bool get isSupported;

  /// Opens the speech data. Takes a moment, and memory until [HearingEngine.close].
  Future<HearingEngine> open(SpeechDataFiles files, {int threads = 4});
}

/// Opened speech data. Works on a thread of its own, so nothing here holds up the screen.
abstract interface class HearingEngine {
  /// Another number of threads, from 1 to 8. Only between two recordings; else [HearingFailureKind.busy].
  Future<void> setThreads(int threads);

  /// Begins a recording in [language], a BCP 47 tag such as `en` or `en-GB`. One at a time; else [HearingFailureKind.busy].
  /// After a [HearingRecording.stop] that is still at work, it waits for that one.
  Future<HearingRecording> start({required String language});

  /// Ends a recording that is running and frees the memory. May be called twice.
  Future<void> close();
}

/// One recording, heard from its first sample on.
abstract interface class HearingRecording {
  /// The sound wanted by [push].
  static const samplesPerSecond = 16000;

  /// Hears [samples] (one channel, [samplesPerSecond], from -1 to 1) and gives the words that are clear now. The last words of
  /// the sound come with a later call, when their sentence has ended. About 30 seconds at a time are usual; a [stop] waits for
  /// at most one sentence. Wait for the answer before the next call.
  Future<List<TimedWord>> push(Float32List samples);

  /// Says that the recording is over, and gives the last words. Nothing can be pushed after it.
  Future<List<TimedWord>> finish();

  /// Ends the recording at once, in the middle of a [push] too: that call, and every later one, fails with
  /// [HearingFailureKind.stopped]. Harmless after [finish].
  Future<void> stop();
}

/// Where the unpacked speech data is. Whoever makes this has checked size and check sum of both files (design D2): the reader
/// behind this port is native code.
final class SpeechDataFiles {
  /// Names both files.
  const SpeechDataFiles({
    required this.recogniser,
    required this.voiceDetector,
  });

  /// Path of the recogniser's file (`.tzf`, unpacked).
  final String recogniser;

  /// Path of the voice detector's file (`.onnx`, unpacked).
  final String voiceDetector;

  /// Without the paths: they name the listener's folders.
  @override
  String toString() => 'SpeechDataFiles';
}

/// One word that was heard, on the clock of the recording. A `HeardWord`, which a map is made from, is on the clock of the audio
/// file: whoever cuts the sound out of the file knows where the recording began.
final class TimedWord {
  /// A word with its time.
  const TimedWord(
    this.text, {
    required this.start,
    required this.end,
    this.isFinal = true,
  });

  /// The word as it was written down, with its punctuation. Content of the book: never log it.
  final String text;

  /// When it begins, counted from the first sample of the recording.
  final Duration start;

  /// When it ends.
  final Duration end;

  /// Whether the word stays as it is. A recogniser that corrects itself gives words with false first and sends them again; the
  /// one in the app gives only words with true.
  final bool isFinal;

  /// Without the word (see [text]).
  @override
  String toString() => 'TimedWord($start to $end)';
}

/// Why hearing failed.
enum HearingFailureKind {
  /// This device or this build has no recogniser.
  unsupported,

  /// A file of the speech data is not there or cannot be read.
  dataMissing,

  /// The speech data is damaged or of another version.
  dataUnusable,

  /// The speech data does not have this language.
  languageUnsupported,

  /// A recording is running, or the answer to the last call has not come yet.
  busy,

  /// The recording was stopped or finished, or the engine closed.
  stopped,

  /// A fault in the recogniser. Close the engine; the file may bring it about again.
  internal,
}

/// The one thing that the methods of this port throw. Holds no path and no word, so it may be logged.
final class HearingFailure implements Exception {
  /// A failure of [kind].
  const HearingFailure(this.kind);

  /// Why.
  final HearingFailureKind kind;

  @override
  String toString() => 'HearingFailure(${kind.name})';
}
