// The gate's way into the device journey "listening" (see
// journey_on_host.dart), with the fake audio backend in real time and silence
// in place of the voice; and its second part, which only a phone runs for
// real, over a fake recogniser.
@Timeout(Duration(seconds: 120))
library;

import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../integration_test/support/narrated_book.dart';
import '../../integration_test/support/real_recognition.dart';
import 'journey_on_host.dart';

void main() {
  test('Android starts nothing without an answer or after a no; after a yes a '
      'pause finds the place, and play brings the text back', () async {
    final result = await journeyOnHost('listening');
    final log = '${result['log']}';
    expect(result['passed'], isTrue, reason: log);
    for (final step in [
      'as installed',
      'left alone',
      'switch',
      'reading',
      'question',
      'goes on',
      'found',
      'back',
      'own mark',
    ]) {
      expect(log, contains('LISTENING $step: '));
    }
    expect(result['report'], [
      '$realRecognitionNotRun, it was not asked: this is no phone',
    ]);
    expect(
      result['pictures'],
      unorderedEquals([
        for (final name in [
          'as-installed',
          'switch',
          'question',
          'found',
          'back',
          'own-mark',
        ])
          'listening-$name.png',
      ]),
    );
  });

  group('the real recogniser', () {
    final recogniser = FakeSpeechWindowRecogniser();
    final story = narratedStory();
    final audio = File('/books/part-1.wav');
    Future<String> ask({bool loadData = false}) => tryRealRecognition(
      recogniser,
      story: story,
      audio: audio,
      loadData: loadData,
    );

    setUp(() {
      recogniser
        ..requests.clear()
        ..prepared.clear()
        ..supportAfterPrepare = SpeechSupport.ready
        ..supportNow = SpeechSupport.ready
        ..answer = (r) => SpeechWindowWords(
          story.first.heard(r.start, r.end),
          system: 'TestSystem',
        );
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

    group('Android without the permission', () {
      for (final support in [
        SpeechSupport.needsPermission,
        SpeechSupport.permissionRefused,
      ]) {
        test('${support.name}: skipped with the reason', () async {
          recogniser.supportNow = support;
          final line = await tryRealRecognition(
            recogniser,
            story: story,
            audio: audio,
            permissionByHand: true,
          );
          expect(line, startsWith('$realRecognitionNotRun, skipped: '));
          expect(line, contains('permission not granted'));
          expect(line, contains(permissionByHandHint));
          expect(recogniser.prepared, isEmpty);
          expect(recogniser.requests, isEmpty);
        });
      }

      test('SPEECH_DATA=1 waits for the person at the device', () {
        for (final granted in [true, false]) {
          fakeAsync((time) {
            recogniser
              ..requests.clear()
              ..supportNow = SpeechSupport.needsPermission;
            final notes = <String>[];
            String? line;
            unawaited(
              tryRealRecognition(
                recogniser,
                story: story,
                audio: audio,
                loadData: true,
                permissionByHand: true,
                note: notes.add,
              ).then((l) => line = l),
            );
            time.elapse(const Duration(seconds: 60));
            expect(line, isNull);
            expect(notes.single, contains(permissionByHandHint));
            if (granted) recogniser.supportNow = SpeechSupport.ready;
            time.elapse(permissionLimit);
            expect(recogniser.requests, hasLength(granted ? 1 : 0));
            if (!granted) expect(line, contains('permission not granted'));
            expect(recogniser.prepared, isEmpty);
          });
        }
      });
    });

    test('SPEECH_DATA=1: the data is loaded once, then it runs', () async {
      recogniser.supportNow = SpeechSupport.needsDownload;
      final line = await ask(loadData: true);
      expect(line, startsWith('$realRecognitionRan, '));
      expect(line, contains('language data loaded for this run in'));
      expect(recogniser.prepared, ['en']);
      expect(recogniser.requests, hasLength(1));
    });

    test('SPEECH_DATA=1: one line of facts, and none without it', () async {
      for (final (support, loadData) in [
        (SpeechSupport.needsDownload, true),
        (SpeechSupport.languageUnsupported, true),
        (SpeechSupport.ready, true),
        (SpeechSupport.ready, false),
      ]) {
        recogniser.supportNow = support;
        final lines = <String>[];
        await tryRealRecognition(
          recogniser,
          story: story,
          audio: audio,
          loadData: loadData,
          note: lines.add,
          facts: (language) async => 'TestSystem language=$language',
        );
        expect(lines, [
          if (loadData) '$realRecognitionFacts: TestSystem language=en',
        ]);
      }
    });

    test('SPEECH_DATA=1: only missing data is loaded', () async {
      for (final support in SpeechSupport.values) {
        if (support == SpeechSupport.needsDownload) continue;
        recogniser.supportNow = support;
        final line = await ask(loadData: true);
        expect(line, isNot(contains('loaded')));
        expect(
          line.startsWith(realRecognitionRan),
          support == SpeechSupport.ready,
        );
      }
      expect(recogniser.prepared, isEmpty);
    });

    test('SPEECH_DATA=1: data that does not come is NOT RUN', () async {
      for (final answer in SpeechSupport.values) {
        if (answer == SpeechSupport.ready) continue;
        recogniser
          ..supportNow = SpeechSupport.needsDownload
          ..supportAfterPrepare = answer;
        final line = await ask(loadData: true);
        expect(line, startsWith('$realRecognitionNotRun, '));
        if (answer == SpeechSupport.languageUnsupported) {
          expect(line, contains('was loaded in'));
          expect(line, contains('no usable model'));
          expect(line, isNot(contains('failed')));
        } else {
          expect(line, contains('loading the language data failed'));
          expect(line, contains('with ${answer.name}'));
        }
      }
      expect(recogniser.requests, isEmpty);
    });

    test('SPEECH_DATA=1: data that takes too long is NOT RUN', () {
      fakeAsync((time) {
        final slow = _NeverLoads();
        String? line;
        unawaited(
          tryRealRecognition(
            slow,
            story: story,
            audio: audio,
            loadData: true,
          ).then((l) => line = l),
        );
        time.elapse(const Duration(minutes: 4, seconds: 59));
        expect(line, isNull);
        time.elapse(const Duration(seconds: 2));
        expect(line, startsWith('$realRecognitionNotRun, '));
        expect(line, contains('longer than 5 minutes'));
        expect(line, contains('is now needsDownload'));
      });
    });

    test('ready: one recognition, counts and the place, no word', () async {
      final line = await ask();
      expect(line, startsWith('$realRecognitionRan, '));
      expect(
        line,
        matches(r'TestSystem, \d+ words in \d+ ms, place found: chapter 1, '),
      );
      expect(recogniser.requests, hasLength(1));
      final request = recogniser.requests.single;
      final heard = story.first.heard(request.start, request.end);
      for (final word in heard.where((w) => w.text.length > 6)) {
        expect(line, isNot(contains(word.text)));
      }
    });

    test('a failed recognition is reported with its cause', () async {
      recogniser.answer = (_) => const SpeechWindowFailed(
        SpeechWindowFailure.failed,
        cause: 'SFSpeechErrorDomain 1',
        system: 'DictationTranscriber',
      );
      final lines = <String>[];
      await expectLater(
        tryRealRecognition(
          recogniser,
          story: story,
          audio: audio,
          note: lines.add,
        ),
        throwsA(isA<TestFailure>()),
      );
      expect(lines.single, startsWith('$realRecognitionFailed, '));
      expect(
        lines.single,
        contains('(failed, SFSpeechErrorDomain 1, DictationTranscriber)'),
      );
    });

    test('Android: the time until it read and the misses come before a success '
        'and before a failure, and a miss is not tried again', () async {
      const facts = 'SpeechRecognizer limit=3000ms read=no misses=1';
      final lines = <String>[];
      Future<String> run() => tryRealRecognition(
        recogniser,
        story: story,
        audio: audio,
        note: lines.add,
        facts: (_) async => facts,
        permissionByHand: true,
      );
      expect(await run(), startsWith(realRecognitionRan));
      expect(lines, ['$realRecognitionFacts after it: $facts']);
      lines.clear();
      recogniser.requests.clear();
      recogniser.answer = (_) => const SpeechWindowFailed(
        SpeechWindowFailure.notStarted,
        cause: 'pipe-not-read',
      );
      await expectLater(run(), throwsA(isA<TestFailure>()));
      expect(lines.first, '$realRecognitionFacts after it: $facts');
      expect(lines.last, contains('(notStarted, pipe-not-read)'));
      expect(recogniser.requests, hasLength(1));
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

/// The language data is on its way for ever.
final class _NeverLoads implements SpeechWindowRecogniser {
  @override
  Future<SpeechSupport> support(String language) async =>
      SpeechSupport.needsDownload;

  @override
  Future<SpeechSupport> prepare(
    String language, {
    Set<String> languagesInUse = const {},
    bool mayAskForMicrophone = false,
  }) => Completer<SpeechSupport>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}
