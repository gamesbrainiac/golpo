/// What the Text tab shows of listening (change locate-by-listening, design
/// D8 and spec "What the Text tab shows"). Places and reasons only: never a
/// recognised word.
library;

import 'listening_policy.dart' show ListeningSkip;

/// Why "Find my place" could not answer.
enum ListeningObstacle {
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

  /// The place contradicts one the listener marked, which stays.
  ownPointStays,

  /// No result within the time limit.
  tooSlow,

  /// The system's recognition failed.
  failed,
}

/// What became of the last recognition.
sealed class ListeningStatus {
  const ListeningStatus();
}

/// Nothing to say.
final class ListeningIdle extends ListeningStatus {
  /// The one value.
  const ListeningIdle();
}

/// "Find my place" is running. An automatic recognition is not announced.
final class ListeningNow extends ListeningStatus {
  /// The one value.
  const ListeningNow();
}

/// The place was found and is stored; `ListeningService.undo` takes it back.
final class ListeningPlaceFound extends ListeningStatus {
  /// A place that was asked for ([requested]) or found by itself.
  const ListeningPlaceFound({required this.requested, required this.canUndo});

  /// Whether the listener asked with "Find my place".
  final bool requested;

  /// False when the place was already known: nothing has changed.
  final bool canUndo;
}

/// "Find my place" found no sure place.
final class ListeningNotSure extends ListeningStatus {
  /// The one value.
  const ListeningNotSure();
}

/// "Find my place" could not run or not be used.
final class ListeningNotAvailable extends ListeningStatus {
  /// Because of [problem].
  const ListeningNotAvailable(this.problem);

  /// Why.
  final ListeningObstacle problem;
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

  /// The answer to show.
  final ListeningStatus status;

  /// The line about another chapter; null when there is none.
  final ChapterSuggestion? suggestion;

  /// Set when the device has answered that it can never listen to this text
  /// ([ListeningObstacle.deviceUnsupported] or
  /// [ListeningObstacle.languageUnsupported]).
  final ListeningObstacle? blocked;
}
