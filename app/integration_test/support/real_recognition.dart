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

/// Far from the text around it: a real voice does not keep a steady pace, so
/// the place where it is worked out from the clock is only right to so many
/// words.
const _tolerance = 25;

/// Asks [recogniser] what it can do for English and answers one line that says
/// whether a recognition ran. It never calls `prepare`: no language data is
/// loaded and no permission is asked for. A device that says `ready` has to
/// find the narrator's place in [story]; if it does not, the test fails.
///
/// The line has counts and places only, never a recognised word.
Future<String> tryRealRecognition(
  SpeechWindowRecogniser recogniser, {
  required List<NarratedChapter> story,
  required File audio,
}) async {
  const language = 'en';
  final support = await recogniser
      .support(language)
      .timeout(
        const Duration(seconds: 30),
        onTimeout: () => fail('`support` gave no answer in 30 seconds'),
      );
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
  if (result is! SpeechWindowWords) {
    fail('support is ready, but the recognition ended with $result');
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
      '$count words in $ms ms, place found: chapter ${place.chapter + 1}, '
      'word ${place.wordOffset} (by the clock about $expected)';
  if (place.chapter != chapter.index ||
      (place.wordOffset - expected).abs() > _tolerance) {
    fail('the place is wrong: $where');
  }
  return '$realRecognitionRan, support for "$language" is ready: $where';
}
