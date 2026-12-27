@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

SpeechWindowRequest _at(int seconds) => SpeechWindowRequest.before(
  Duration(seconds: seconds),
  location: '/books/secret.mp3',
  language: 'en',
);

const _words = SpeechWindowWords([
  RecognisedWord('whispered', startMs: 0, endMs: 400),
]);

void main() {
  group('the window', () {
    test('is the 15 seconds before the position', () {
      final request = _at(720);
      expect(request.start, const Duration(seconds: 705));
      expect(request.end, const Duration(seconds: 720));
      expect(request.duration, SpeechWindowRequest.usualLength);
    });

    test('is cut off at the start of the file', () {
      final request = _at(6);
      expect(request.start, Duration.zero);
      expect(request.duration, const Duration(seconds: 6));
      expect(request.duration < SpeechWindowRequest.shortestAutomatic, isTrue);
      expect(_at(-1).duration, Duration.zero);
    });
  });

  test('no text form names a word or the file', () {
    expect('${_words.words} $_words', isNot(contains('whispered')));
    expect('${_at(20)}', isNot(contains('secret')));
  });

  group('the fake', () {
    test('answers a request by hand', () async {
      final fake = FakeSpeechWindowRecogniser();
      final result = fake.recognise(_at(20));
      expect(fake.isRunning, isTrue);
      fake.complete(_words);
      expect(await result, same(_words));
      expect(fake.isRunning, isFalse);
      expect(fake.requests, hasLength(1));
    });

    test('drops a late answer after a cancel', () async {
      final late = Completer<SpeechWindowResult>();
      final fake = FakeSpeechWindowRecogniser(answer: (_) => late.future);
      final result = fake.recognise(_at(20));
      await fake.cancel();
      expect(await result, isA<SpeechWindowCancelled>());
      expect(fake.cancelled, 1);

      fake.answer = null;
      final next = fake.recognise(_at(40));
      late.complete(_words);
      await pumpEventQueue();
      expect(fake.isRunning, isTrue, reason: 'the old answer is not for it');
      fake.complete(const SpeechWindowWords([]));
      expect((await next as SpeechWindowWords).words, isEmpty);
    });

    test('runs one request at a time', () async {
      final fake = FakeSpeechWindowRecogniser();
      final first = fake.recognise(_at(20));
      final second = fake.recognise(_at(40));
      expect(await first, isA<SpeechWindowCancelled>());
      fake.complete(_words);
      expect(await second, same(_words));
    });

    test('recognises nothing before it is ready', () async {
      final fake = FakeSpeechWindowRecogniser(
        supportNow: SpeechSupport.needsDownload,
      );
      expect(await fake.support('en'), SpeechSupport.needsDownload);
      final refused = await fake.recognise(_at(20));
      expect(
        (refused as SpeechWindowFailed).reason,
        SpeechWindowFailure.notReady,
      );

      expect(
        await fake.prepare('en', languagesInUse: {'en', 'de'}),
        SpeechSupport.ready,
      );
      expect(fake.prepared, ['en']);
      expect(fake.lastLanguagesInUse, {'en', 'de'});
      expect(await fake.support('en'), SpeechSupport.ready);
    });

    test('refuses a file whose clock is uncertain', () async {
      final fake = FakeSpeechWindowRecogniser()
        ..unreliableFiles.add('/books/secret.mp3');
      final refused = await fake.recognise(_at(20));
      expect(
        (refused as SpeechWindowFailed).reason,
        SpeechWindowFailure.clockUncertain,
      );
      expect(fake.isRunning, isFalse);
    });

    test('reports the load it is given', () async {
      final fake = FakeSpeechWindowRecogniser(
        loadNow: const DeviceLoad(lowPower: true),
      );
      expect(await fake.load(), const DeviceLoad(lowPower: true));
      expect(await fake.load(), isNot(const DeviceLoad(hot: true)));
    });
  });
}
