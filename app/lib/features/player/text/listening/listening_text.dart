import 'package:golpo_core/golpo_core.dart';

// The words of finding the place by listening in the Text tab
// (locate-by-listening tasks 6.2, 6.3 and 6.11, spec "What the Text tab shows"
// and "Another chapter is only suggested").

/// Said when the listener's scrolling ended following while listening works:
/// no button is there to bring the text back.
const String followingEnded =
    'The text no longer follows the audio. Pressing play brings it back.';

/// Said when play has brought the text back.
const String followingAgain = 'The text follows the audio again';

/// The place was found; said once.
const String placeFoundLabel = 'Place found';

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

/// Why it cannot listen, where the Text tab says so. Everything else is only in
/// Settings, "Last attempts".
String listeningProblemText(ListeningProblem problem) => switch (problem) {
  ListeningProblem.deviceUnsupported =>
    'This device or system version cannot recognise speech by itself.',
  ListeningProblem.languageUnsupported =>
    'This device does not recognise the language of this text.',
  ListeningProblem.needsPermission =>
    'Golpo needs your permission for speech recognition.',
  ListeningProblem.permissionRefused =>
    'Golpo may not use speech recognition. You can allow it in the system '
        'settings.',
  ListeningProblem.microphoneRisk =>
    'Golpo has switched listening off on this device: its speech recognition '
        'may have opened the microphone. Nothing was recorded. Settings says '
        'more.',
  _ => 'That did not work. Nothing has changed.',
};
