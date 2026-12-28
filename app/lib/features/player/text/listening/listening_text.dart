import 'package:golpo/features/companion_text/card_state.dart'
    show CompanionCardText;
import 'package:golpo_core/golpo_core.dart';

// The words of "Find my place" in the Text tab (locate-by-listening tasks 6.2
// and 6.3, spec "What the Text tab shows" and "Another chapter is only
// suggested").

/// The name of the ear.
const String findMyPlaceLabel = 'Find my place';

/// The spoken hint of the ear while it stands in for the position button.
const String findMyPlaceHint =
    'Brings the text back to the audio and listens for the place';

/// Said when the listener's scrolling ended following and only the ear is
/// there to bring the text back.
const String followingEnded = 'The text no longer follows the audio';

/// Said after the ear's "Go to the estimated position".
const String followingAgain = 'The text follows the audio again';

/// While a recognition the listener asked for runs.
const String listeningNowLabel = 'Listening...';

/// The ear before any place was found.
const String placeNoneLabel = 'No place found yet';

/// The place was found; said once.
const String placeFoundLabel = 'Place found';

/// The ear when "Find my place" did not find a place.
const String placeNotFoundLabel = 'Place not found';

/// The screen reader action that says again why there is no place.
const String sayWhyLabel = 'Say why again';

/// The text has no words that can be searched.
const String textNotSearchable = 'This does not work with this text.';

/// No sure place.
const String placeNotSureLabel =
    'The place was not found. Trying again a little later can help.';

/// Said after "Not now" to the language data.
const String languageDataNotLoaded = 'No language data is loaded';

/// Said after "Not now" to the permission.
const String notAllowedNow = 'Speech recognition is not used';

/// Accepts the suggested chapter.
const String matchThisChapterLabel = 'Match this chapter';

/// Leaves the match as it is.
const String notNowLabel = 'Not now';

/// Said after [notNowLabel].
const String notNowSaid = 'The chapter match stays as it is';

/// "This sounds like chapter 7, The Arrival." [label] is the chapter as the
/// reader names it ("Chapter 7, The Arrival").
String soundsLike(String label) {
  final said = label.startsWith('Chapter ')
      ? 'chapter ${label.substring('Chapter '.length)}'
      : label;
  return 'This sounds like $said.';
}

/// Why "Find my place" could not answer, and what helps.
String listeningProblemText(ListeningProblem problem) => switch (problem) {
  ListeningProblem.notReady => 'This is not ready yet. Try again in a moment.',
  ListeningProblem.wholeBookOff =>
    'This audiobook has no chapters. First turn on '
        '"${CompanionCardText.wholeBookSwitch}" on the audiobook page.',
  ListeningProblem.audioNotOnDevice =>
    'This part of the audiobook is not on this device.',
  ListeningProblem.fileUnsuitable => 'This does not work with this audio file.',
  ListeningProblem.deviceUnsupported =>
    'This device or system version cannot recognise speech by itself.',
  ListeningProblem.languageUnsupported =>
    'This device does not recognise the language of this text.',
  ListeningProblem.needsDownload =>
    'The language data for this text is not on this device.',
  ListeningProblem.needsPermission =>
    'Golpo needs your permission for speech recognition.',
  ListeningProblem.permissionRefused =>
    'Golpo may not use speech recognition. You can allow it in the system '
        'settings.',
  ListeningProblem.microphoneRisk =>
    'Golpo has switched listening off on this device: its speech recognition '
        'may have opened the microphone. Nothing was recorded. Settings says '
        'more.',
  ListeningProblem.otherRecording =>
    'Another app began to record, so Golpo stopped listening. Try again when '
        'it has finished.',
  ListeningProblem.ownPointStays =>
    'You marked another place near here yourself, and that stays.',
  ListeningProblem.tooSlow => 'That took too long. Nothing has changed.',
  ListeningProblem.audioUnreadable =>
    'The audio file cannot be read here. Another place or a new copy of the '
        'file can help.',
  ListeningProblem.recognitionFailed =>
    'The speech recognition of this device failed. Try again in a moment.',
  ListeningProblem.textUnsearchable =>
    'The text could not be searched. Opening it again can help.',
  ListeningProblem.failed => 'That did not work. Nothing has changed.',
};

/// The missing permission on Android. Only the switch in Settings asks for it
/// (design D6), so this is a reason and no question.
const String microphoneNeededLabel =
    'Golpo does not have the microphone permission, which Android\'s speech '
    'recognition needs. "Find the place by listening" in Settings explains it.';
