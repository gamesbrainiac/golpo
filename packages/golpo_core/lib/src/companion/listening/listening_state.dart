/// What the Text tab shows of listening (change locate-by-listening, design
/// D8 and spec "What the Text tab shows"). Places and reasons only: never a
/// recognised word.
library;

import 'listening_policy.dart' show ListeningSkip;

/// Why listening could not answer.
enum ListeningProblem {
  /// See [ListeningSkip.noAudio] and [ListeningSkip.noText].
  notReady,

  /// See [ListeningSkip.wholeBookOff].
  wholeBookOff,

  /// This part of the book is not on the device.
  audioNotOnDevice,

  /// See [ListeningSkip.fileUnsuitable].
  fileUnsuitable,

  /// See [ListeningSkip.deviceUnsupported].
  deviceUnsupported,

  /// See [ListeningSkip.languageUnsupported].
  languageUnsupported,

  /// See [ListeningSkip.needsDownload].
  needsDownload,

  /// See [ListeningSkip.needsPermission].
  needsPermission,

  /// See [ListeningSkip.permissionRefused].
  permissionRefused,

  /// See [ListeningSkip.microphoneRisk].
  microphoneRisk,

  /// Another app began to record, so the recognition was stopped (Android).
  otherRecording,

  /// The place contradicts one the listener marked, which stays.
  ownPointStays,

  /// No result within the time limit.
  tooSlow,

  /// This audio file, or this place in it, cannot be read. Another moment or
  /// another file of the book may do.
  audioUnreadable,

  /// The system's recognition failed, also when it was tried once more, or did
  /// not start in time.
  recognitionFailed,

  /// The linked text could not be read or searched.
  textUnsearchable,

  /// Anything else went wrong.
  failed,
}

/// Why no sure place was found.
enum ListeningDoubt {
  /// Too few seconds since the start of the chapter or of the file.
  tooLittleAudio,

  /// Nothing was recognised: silence, music, or a voice the system does not
  /// understand.
  noWords,

  /// Too few words, or only words that say nothing about the place.
  tooFewWords,

  /// The words are at several places.
  severalPlaces,

  /// A place looks similar, but too many words differ.
  tooLittleAgreement,

  /// Nothing in the text resembles the words: another edition, an
  /// announcement, or another language.
  notInText,

  /// The words are in another chapter, not clearly enough to suggest it.
  otherChapter,
}

/// What came of the last time Golpo listened, or would have. A new object each
/// time, also with the same content.
sealed class ListeningStatus {
  const ListeningStatus();
}

/// Nothing to say.
final class ListeningIdle extends ListeningStatus {
  /// The one value.
  const ListeningIdle();
}

/// The place is sure: found and stored just now, or known by a correction
/// point nearby, so that nothing was recognised.
final class ListeningPlaceSure extends ListeningStatus {
  /// A sure place.
  const ListeningPlaceSure({required this.pressed, required this.changed});

  /// Whether the listener pressed play or pause for it; false for an opened
  /// Text tab.
  final bool pressed;

  /// Whether a new point was stored, so that the estimate changes.
  final bool changed;
}

/// No sure place was found.
final class ListeningNotSure extends ListeningStatus {
  /// Because of [doubt], when known.
  const ListeningNotSure([this.doubt]);

  /// Why; for the list of last attempts.
  final ListeningDoubt? doubt;
}

/// Listening could not run, or its answer not be used.
final class ListeningNotAvailable extends ListeningStatus {
  /// Because of [problem].
  const ListeningNotAvailable(this.problem);

  /// Why.
  final ListeningProblem problem;
}

/// The words are surely in another text chapter than the matched one.
final class ChapterSuggestion {
  /// A suggestion.
  const ChapterSuggestion({
    required this.audioChapter,
    required this.textChapter,
    required this.wordOffset,
    required this.audioMs,
    required this.chapterMs,
  });

  /// The audio chapter that was heard.
  final int audioChapter;

  /// The text chapter the words are in.
  final int textChapter;

  /// The last heard word in that text chapter.
  final int wordOffset;

  /// When it was read, in ms after the start of the audio chapter.
  final int audioMs;

  /// How long the audio chapter is.
  final int chapterMs;

  @override
  String toString() =>
      'ChapterSuggestion(audio $audioChapter, text $textChapter)';
}

/// All of it.
final class ListeningState {
  /// A state.
  const ListeningState({
    this.status = const ListeningIdle(),
    this.suggestion,
    this.blocked,
  });

  /// See [ListeningStatus].
  final ListeningStatus status;

  /// The line about another chapter; null when there is none.
  final ChapterSuggestion? suggestion;

  /// Why the device does not listen to this text as things are, by its last
  /// answer: what it cannot do, or a permission or language data that is
  /// missing. Null when it can, and while nobody has asked it.
  final ListeningProblem? blocked;
}
