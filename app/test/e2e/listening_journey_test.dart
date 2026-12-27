// The gate's way into the device journey "listening" (see
// journey_on_host.dart), with the fake audio backend in real time and silence
// in place of the voice; and its second part, which only an iPhone runs for
// real, over a fake recogniser.
@Timeout(Duration(seconds: 120))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../integration_test/support/narrated_book.dart';
import '../../integration_test/support/real_recognition.dart';
import 'journey_on_host.dart';

void main() {
  test('a pause and "Find my place" find the place', () async {
    final result = await journeyOnHost('listening');
    final log = '${result['log']}';
    expect(result['passed'], isTrue, reason: log);
    for (final step in [
      'switch',
      'reading',
      'cancelled',
      'found',
      'undone',
      'asked',
      'own mark',
    ]) {
      expect(log, contains('LISTENING $step: '));
    }
    expect(result['report'], [
      '$realRecognitionNotRun, it was not asked: this is no iPhone',
    ]);
    expect(
      result['pictures'],
      unorderedEquals([
        for (final name in ['switch', 'found', 'asked', 'own-mark'])
          'listening-$name.png',
      ]),
    );
  });

  group('the real recogniser', () {
    final recogniser = FakeSpeechWindowRecogniser();
    final story = narratedStory();
    final audio = File('/books/part-1.wav');
    Future<String> ask() =>
        tryRealRecognition(recogniser, story: story, audio: audio);

    setUp(() {
      recogniser
        ..requests.clear()
        ..supportNow = SpeechSupport.ready
        ..answer = (r) => SpeechWindowWords(story.first.heard(r.start, r.end));
    });

    test('the story is counted as the app counts it', () {
      for (final chapter in story) {
        for (final block in chapter.blocks) {
          expect(countWords(block), block.split(' ').length);
        }
      }
    });

    for (final support in SpeechSupport.values) {
      if (support == SpeechSupport.ready) continue;
      test('${support.name}: nothing runs, and the line says so', () async {
        recogniser.supportNow = support;
        final line = await ask();
        expect(line, startsWith('$realRecognitionNotRun, '));
        expect(line, contains(support.name));
        expect(line, contains('not available here'));
        expect(recogniser.requests, isEmpty);
        expect(recogniser.prepared, isEmpty);
      });
    }

    test('ready: one recognition, counts and the place, no word', () async {
      final line = await ask();
      expect(line, startsWith('$realRecognitionRan, '));
      expect(line, matches(r'\d+ words in \d+ ms, place found: chapter 1, '));
      expect(recogniser.requests, hasLength(1));
      final request = recogniser.requests.single;
      final heard = story.first.heard(request.start, request.end);
      for (final word in heard.where((w) => w.text.length > 6)) {
        expect(line, isNot(contains(word.text)));
      }
    });

    test('ready, but it fails, hears nothing or is wrong: a failure', () async {
      final later = story.first.inside(6);
      for (final (answer, why) in [
        (const SpeechWindowFailed(SpeechWindowFailure.failed), 'ended with'),
        (const SpeechWindowWords([]), 'no word'),
        (
          SpeechWindowWords([
            for (var i = 0; i < 30; i++) RecognisedWord('nothing$i'),
          ]),
          'not sure',
        ),
        (
          SpeechWindowWords(
            story.first.heard(later - const Duration(seconds: 15), later),
          ),
          'the place is wrong',
        ),
      ]) {
        recogniser.answer = (_) => answer;
        await expectLater(
          ask(),
          throwsA(
            isA<TestFailure>().having(
              (f) => f.message,
              'message',
              contains(why),
            ),
          ),
        );
      }
    });
  });
}
