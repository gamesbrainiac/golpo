import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo_core/golpo_core.dart';

// Every word of "Last attempts" (locate-by-listening task 6.5, requirement "A
// failure of listening can be explained"). An attempt holds no word that was
// heard and nothing that names the book, so neither does a text made of it.

/// The entry in Settings and the title of the screen.
const listeningAttemptsLabel = 'Last attempts';

/// What the list is, above it.
const listeningAttemptsSentence =
    'How the last $_limit attempts to find your place went. Nothing that was '
    'heard is kept here, and no book is named. The list stays on this device '
    'and is empty again when Golpo closes or the switch is turned off.';
const _limit = ListeningAttemptLog.limit;

/// Before the first attempt.
const listeningAttemptsEmpty =
    'No attempts yet. Open the text of an audiobook and choose "Find my '
    'place".';

/// The button that copies all.
const listeningAttemptsCopy = 'Copy';

/// Its spoken name.
const listeningAttemptsCopySpoken = 'Copy the last attempts';

/// Shown and said after it.
const listeningAttemptsCopied = 'The last attempts are copied';

/// When it did not work.
const listeningAttemptsCopyFailed =
    "Couldn't copy the last attempts. Try again.";

/// How an attempt ended.
String attemptResultText(ListeningAttempt attempt) => switch (attempt.result) {
  ListeningAttemptResult.found => 'Place found',
  ListeningAttemptResult.otherChapter => 'Another chapter suggested',
  ListeningAttemptResult.notSure => 'Not sure',
  ListeningAttemptResult.notAvailable => 'Did not work',
};

/// When, and who asked.
String attemptTimeText(ListeningAttempt attempt) {
  final t = attempt.at.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final asked = switch (attempt.trigger) {
    ListeningTrigger.request => 'asked for',
    ListeningTrigger.pause => 'by itself after a pause',
    ListeningTrigger.textOpened => 'by itself when the text opened',
  };
  return '${t.year}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}:${two(t.minute)}:${two(t.second)}, $asked';
}

/// The reason in words and the facts, one line each.
List<String> attemptLines(ListeningAttempt attempt) => [
  if (attempt.problem case final problem?) 'Reason: ${_problem(problem)}',
  if (attempt.doubt case final doubt?) 'Reason: ${_doubt(doubt)}',
  for (final (i, fault) in attempt.faults.indexed)
    'Cause${attempt.faults.length > 1 ? ' ${i + 1}' : ''}: $fault',
  if (attempt.words case final words?)
    [
      'Heard: ${_count(words, 'word')}',
      if (attempt.agreeing case final agreeing?)
        '$agreeing agree with the text',
      if (attempt.confidence case final confidence?)
        'confidence ${(confidence * 100).round()} %',
    ].join(', '),
  if (attempt.system case final system?) 'Recogniser: $system',
  if (attempt.audio case final audio?)
    'Audio: ${[audio.kind ?? 'unknown kind', ?audio.codec, if (audio.sampleRate case final rate?) '$rate Hz', if (audio.channels case final channels?) _count(channels, 'channel'), if (audio.read case final read?) '${_seconds(read)} read'].join(', ')}',
  if (attempt.audio case final audio?
      when audio.megabytes != null || audio.minutes != null)
    'File: ${[if (audio.megabytes case final size?) 'about $size MB', if (audio.minutes case final length?) 'about $length min'].join(', ')}',
  'Wanted: ${_seconds(attempt.window)}. Took: ${_seconds(attempt.took)}.',
  if (attempt.audio case final audio? when _steps(audio).isNotEmpty)
    'Steps: ${_steps(audio).join(', ')}',
];

/// All of [attempts] as text, for a message to somebody who can help.
String attemptsCopyText(
  List<ListeningAttempt> attempts, {
  required AppInfo app,
  required String system,
}) => [
  'Golpo ${app.version} (${app.buildNumber}), $system',
  for (final attempt in attempts)
    [
      '${attemptTimeText(attempt)}: ${attemptResultText(attempt)}',
      ...attemptLines(attempt),
    ].join('\n'),
].join('\n\n');

List<String> _steps(SpeechAudioFacts audio) => [
  if (audio.waited case final waited?)
    '${_seconds(waited)} waiting for a cancelled attempt',
  if (audio.opened case final opened?) '${_seconds(opened)} to open',
  if (audio.cut case final cut?) '${_seconds(cut)} to cut',
  if (audio.recognised case final recognised?)
    '${_seconds(recognised)} to recognise',
];

String _count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';

String _seconds(Duration d) =>
    '${(d.inMilliseconds / 1000).toStringAsFixed(1)} s';

String _problem(ListeningProblem problem) => switch (problem) {
  ListeningProblem.notReady => 'the audio or the text was not ready',
  ListeningProblem.wholeBookOff =>
    'no chapters, and the estimate over the whole book is off',
  ListeningProblem.audioNotOnDevice => 'this audio is not on the device',
  ListeningProblem.fileUnsuitable =>
    'the player cannot tell the exact time in this kind of file',
  ListeningProblem.deviceUnsupported =>
    'this device has no speech recognition of its own',
  ListeningProblem.languageUnsupported =>
    'the device does not recognise the language of the text',
  ListeningProblem.needsDownload => 'the language data is missing',
  ListeningProblem.needsPermission => 'the permission was not asked for yet',
  ListeningProblem.permissionRefused => 'the permission is refused',
  ListeningProblem.microphoneRisk =>
    'the microphone may have been opened, so listening ended on this device',
  ListeningProblem.otherRecording =>
    'an app began to record, so the recognition was stopped',
  ListeningProblem.ownPointStays => 'a place you marked yourself stays',
  ListeningProblem.tooSlow => 'it took too long',
  ListeningProblem.audioUnreadable => 'the audio file could not be read',
  ListeningProblem.recognitionFailed =>
    'the speech recognition of the device failed',
  ListeningProblem.textUnsearchable => 'the text could not be searched',
  ListeningProblem.failed => 'something else went wrong',
};

String _doubt(ListeningDoubt doubt) => switch (doubt) {
  ListeningDoubt.tooLittleAudio =>
    'too little audio since the start of the chapter',
  ListeningDoubt.noWords => 'no words were heard',
  ListeningDoubt.tooFewWords => 'too few words were heard',
  ListeningDoubt.severalPlaces => 'the words fit several places',
  ListeningDoubt.tooLittleAgreement =>
    'a place is similar, but too many words differ',
  ListeningDoubt.notInText => 'nothing in the text is like the words',
  ListeningDoubt.otherChapter =>
    'perhaps another chapter, but not clearly enough',
};
