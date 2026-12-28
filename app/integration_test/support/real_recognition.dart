// The second part of the journey "listening" (locate-by-listening design D11):
// what the device's own speech recognition says it can do, and ONE recognition
// where it is ready.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import 'narrated_book.dart';

/// The words every answer begins with. A journey that did not recognise
/// anything says NOT RUN, and nothing else may be read from its PASS.
const realRecognitionRan = 'real recognition: RAN';
const realRecognitionNotRun = 'real recognition: NOT RUN';

/// The system said that it is ready, and it did not work: the journey fails.
const realRecognitionFailed = 'real recognition: FAILED';

/// Names and numbers of the system, printed with `SPEECH_DATA=1`.
const realRecognitionFacts = 'speech systems';

/// Far from the text around it: a real voice does not keep a steady pace, so
/// the place where it is worked out from the clock is only right to so many
/// words.
const _tolerance = 25;

/// Android only: how long the journey waits for the person at the device to
/// give the permission, with `SPEECH_DATA=1`.
const permissionLimit = Duration(seconds: 240);

/// How to do that. Every run installs the test copy anew, so there is no
/// other moment for it.
const permissionByHandHint =
    'open the settings of "Golpo test" on the device, Permissions, '
    'Microphone, and allow it';

/// How long the system may take to load its language data.
const _loadLimit = Duration(minutes: 5);

/// Asks [recogniser] what it can do for English and answers one line that says
/// whether a recognition ran. A device that says `ready` has to find the
/// narrator's place in [story]; if it does not, the test fails.
///
/// It loads nothing and asks for no permission, unless the person who started
/// the run wanted the language data ([loadData], `SPEECH_DATA=1`): then, and
/// only when nothing but that data is missing, it calls `prepare` once, as the
/// answer "Download" does in the app. Data that does not come is no failure.
///
/// On Android ([permissionByHand]) the recogniser needs the microphone
/// permission. This never asks for it: without it the line says so, and with
/// [loadData] it first waits for the person at the device ([permissionLimit]).
///
/// Golpo recognises nothing while it is not seen, so after a visit to the
/// device's settings the run also waits until it [isInFront] again.
///
/// The line has counts, names and places only, never a recognised word. [note]
/// gets it before a failed recognition fails the test, so that the command
/// shows it then too. With [loadData] it also gets one line of [facts], what
/// the systems themselves say, before the recognition starts.
Future<String> tryRealRecognition(
  SpeechWindowRecogniser recogniser, {
  required List<NarratedChapter> story,
  required File audio,
  bool loadData = false,
  void Function(String line) note = _toNobody,
  Future<String> Function(String language)? facts,
  bool permissionByHand = false,
  bool Function()? isInFront,
}) async {
  const language = 'en';
  Future<SpeechSupport> ask() => recogniser
      .support(language)
      .timeout(
        const Duration(seconds: 30),
        onTimeout: () => fail('`support` gave no answer in 30 seconds'),
      );

  bool noPermission(SpeechSupport s) =>
      permissionByHand &&
      (s == SpeechSupport.needsPermission ||
          s == SpeechSupport.permissionRefused);

  var support = await ask();
  if (loadData && noPermission(support)) {
    note(
      'waiting ${permissionLimit.inSeconds} s for the permission: '
      '$permissionByHandHint',
    );
    for (var s = 0; s < permissionLimit.inSeconds; s += 2) {
      await Future<void>.delayed(const Duration(seconds: 2));
      support = await ask();
      if (!noPermission(support) && (isInFront?.call() ?? true)) break;
    }
  }
  if (noPermission(support)) {
    return '$realRecognitionNotRun, skipped: permission not granted. This '
        'journey never asks for it. Run it with SPEECH_DATA=1 and, while it '
        'waits, $permissionByHandHint';
  }
  var loaded = '';
  Future<void> noteFacts() async {
    if (!loadData || facts == null) return;
    final line = await facts(language).timeout(
      const Duration(seconds: 30),
      onTimeout: () => 'no answer in 30 seconds',
    );
    note('$realRecognitionFacts: $line');
  }

  if (loadData && support == SpeechSupport.needsDownload) {
    final watch = Stopwatch()..start();
    final answer = await recogniser
        .prepare(language, languagesInUse: {language})
        .then<SpeechSupport?>((s) => s)
        .timeout(_loadLimit, onTimeout: () => null);
    support = await ask();
    await noteFacts();
    if (answer == null) {
      return '$realRecognitionNotRun, loading the language data took longer '
          'than ${_loadLimit.inMinutes} minutes, support for "$language" is '
          'now ${support.name}';
    }
    if (support == SpeechSupport.languageUnsupported) {
      // Every step ended without an error.
      return '$realRecognitionNotRun, the language data for "$language" was '
          'loaded in ${watch.elapsed.inSeconds} s, but there is no usable '
          'model here (support is now ${support.name})';
    }
    if (support != SpeechSupport.ready) {
      return '$realRecognitionNotRun, loading the language data failed after '
          '${watch.elapsed.inSeconds} s with ${answer.name}, support for '
          '"$language" is now ${support.name}';
    }
    loaded =
        ' (language data loaded for this run in '
        '${watch.elapsed.inSeconds} s)';
  } else {
    await noteFacts();
  }
  if (support != SpeechSupport.ready) {
    return '$realRecognitionNotRun, support for "$language" is '
        '${support.name}: real recognition is not available here';
  }

  final chapter = story.first;
  final end = chapter.inside(4);
  final request = SpeechWindowRequest.before(
    end,
    location: audio.path,
    language: language,
  );
  final watch = Stopwatch()..start();
  final result = await recogniser
      .recognise(request)
      .timeout(
        const Duration(seconds: 60),
        onTimeout: () async {
          await recogniser.cancel();
          fail('support is ready, but no recognition ended in 60 seconds');
        },
      );
  final ms = watch.elapsedMilliseconds;
  if (permissionByHand && facts != null) {
    // How soon the recogniser read the pipe ("read=520ms", or "read=no"), and
    // how many in a row did not in time (design D6). Also before a failure.
    note('$realRecognitionFacts after it: ${await facts(language)}');
  }
  if (result is! SpeechWindowWords) {
    // Reason, technical cause and the system that was used.
    final line =
        'support is ready$loaded, but the recognition ended with $result';
    note('$realRecognitionFailed, $line');
    fail(line);
  }
  final count = result.words.length;
  if (count == 0) fail('support is ready, but no word was recognised');

  final builder = WordIndexBuilder(chapterCount: story.length);
  for (final c in story) {
    builder.addChapter(c.text);
  }
  final place = await findByListening(
    heard: HeardWindow(
      words: result.words,
      startMs: request.start.inMilliseconds,
      endMs: request.end.inMilliseconds,
    ),
    index: builder.finish(1),
    readChapter: (c) => story[c].text,
  );
  if (place is! ListeningFound) {
    fail('$count words were recognised in $ms ms, but the place is not sure');
  }
  final expected = chapter.wordsSaidAt(Duration(milliseconds: place.audioMs));
  final where =
      '${result.system ?? 'an unnamed system'}, $count words in $ms ms, '
      'place found: chapter ${place.chapter + 1}, '
      'word ${place.wordOffset} (by the clock about $expected)';
  if (place.chapter != chapter.index ||
      (place.wordOffset - expected).abs() > _tolerance) {
    fail('the place is wrong: $where');
  }
  return '$realRecognitionRan, support for "$language" is ready$loaded: '
      '$where';
}

void _toNobody(String line) {}
