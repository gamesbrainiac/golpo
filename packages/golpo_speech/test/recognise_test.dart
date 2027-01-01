// Real recognition of a public-domain sentence. Needs the library and the speech data on this computer, else it says what is
// missing and skips; it never downloads anything.
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_speech/golpo_speech.dart';
import 'package:test/test.dart';

import 'support/speech.dart';

List<String> plain(Iterable<String> words) => [
  for (final word in words)
    word.toLowerCase().replaceAll(RegExp("[^a-z']"), ''),
];

void main() {
  const recogniser = NativeWordRecogniser();
  Future<HearingEngine> open({int threads = 4}) async {
    final engine = await recogniser.open(speechData, threads: threads);
    addTearDown(engine.close);
    return engine;
  }

  group('with the speech data', () {
    test('a sentence comes back with the time of every word', () async {
      final engine = await open();
      final recording = await engine.start(language: 'en');
      final sound = sentence();
      final words = [
        ...await recording.push(sound),
        ...await recording.finish(),
      ];
      expect(plain(words.map((w) => w.text)), plain(sentenceText.split(' ')));
      expect(words.every((w) => w.isFinal), isTrue);
      var last = Duration.zero;
      for (final word in words) {
        expect(word.start, greaterThanOrEqualTo(last));
        expect(word.end, greaterThan(word.start));
        last = word.start;
      }
      // Times from another recogniser, which heard the whole chapter.
      Duration at(String text) =>
          words.firstWhere((w) => plain([w.text]).single == text).start;
      void near(Duration found, int expected) => expect(
        (found.inMilliseconds - expected).abs(),
        lessThan(300),
        reason: '$found',
      );
      near(at('budapest'), 560);
      near(at('wonderful'), 1760);
      near(at('train'), 4460);
      near(at('streets'), 6200);
    });

    test('pieces and threads change nothing', () async {
      final engine = await open(threads: 1);
      Future<List<(String, Duration)>> hear(int samples) async {
        final recording = await engine.start(language: 'en-GB');
        final sound = sentence();
        final words = <TimedWord>[];
        for (var at = 0; at < sound.length; at += samples) {
          final end = at + samples;
          words.addAll(
            await recording.push(
              sound.sublist(at, end < sound.length ? end : null),
            ),
          );
        }
        words.addAll(await recording.finish());
        return [for (final w in words) (w.text, w.start)];
      }

      final whole = await hear(1 << 30);
      await engine.setThreads(3);
      expect(await hear(7001), whole);
      expect(whole, isNotEmpty);
    });

    test('broken samples and silence do no harm', () async {
      final engine = await open();
      final recording = await engine.start(language: 'en');
      final odd = Float32List(32000)
        ..fillRange(0, 8000, double.nan)
        ..fillRange(8000, 16000, double.infinity)
        ..fillRange(16000, 24000, -1e30);
      await recording.push(odd);
      await recording.push(Float32List(0));
      await recording.push(Float32List(160000));
      await recording.finish();
      await expectLater(
        recording.push(Float32List(1)),
        throwsA(failure(HearingFailureKind.stopped)),
      );
    });

    test('a stop gets in while a push is at work', () async {
      final engine = await open();
      final recording = await engine.start(language: 'en');
      final one = sentence();
      // Two minutes: far more than one piece.
      final long = Float32List(one.length * 17);
      for (var i = 0; i < 17; i++) {
        long.setAll(i * one.length, one);
      }
      final pushed = expectLater(
        recording.push(long),
        throwsA(failure(HearingFailureKind.stopped)),
      );
      await expectLater(
        recording.push(one),
        throwsA(failure(HearingFailureKind.busy)),
      );
      await recording.stop();
      await pushed;
      // The engine goes on with the next recording.
      final next = await engine.start(language: 'en');
      expect([...await next.push(one), ...await next.finish()], isNotEmpty);
    });

    test(
      'a start that does not wait for the stop gets a new recording',
      () async {
        final engine = await open();
        final one = sentence();
        final long = Float32List.fromList([
          for (var i = 0; i < 20; i++) ...one,
        ]);
        for (var round = 0; round < 3; round++) {
          final old = await engine.start(language: 'en');
          final pushed = expectLater(
            old.push(long),
            throwsA(failure(HearingFailureKind.stopped)),
          );
          await Future<void>.delayed(const Duration(milliseconds: 100));
          final stopped = old.stop();
          final next = await engine.start(language: 'en');
          expect([
            ...await next.push(Float32List(160000)),
            ...await next.finish(),
          ], isEmpty);
          await pushed;
          await stopped;
        }
        // No recording of the library is left: else it refuses another number.
        await engine.setThreads(2);
        final last = await engine.start(language: 'en');
        unawaited(
          expectLater(
            last.push(long),
            throwsA(failure(HearingFailureKind.stopped)),
          ),
        );
        unawaited(last.stop());
        await engine.setThreads(3);
        // Closed while a start waits for the old push.
        final old = await engine.start(language: 'en');
        final pushed = expectLater(
          old.push(long),
          throwsA(failure(HearingFailureKind.stopped)),
        );
        unawaited(old.stop());
        final late = engine.start(language: 'en');
        await engine.close();
        await pushed;
        await expectLater(
          (await late).push(one),
          throwsA(failure(HearingFailureKind.stopped)),
        );
      },
    );

    test('one recording at a time, in a language of the data', () async {
      final engine = await open();
      await expectLater(
        engine.start(language: 'de'),
        throwsA(failure(HearingFailureKind.languageUnsupported)),
      );
      final recording = await engine.start(language: 'en');
      await expectLater(
        engine.start(language: 'en'),
        throwsA(failure(HearingFailureKind.busy)),
      );
      await expectLater(
        engine.setThreads(2),
        throwsA(failure(HearingFailureKind.busy)),
      );
      await engine.close();
      await engine.close();
      await recording.stop();
      await expectLater(
        recording.finish(),
        throwsA(failure(HearingFailureKind.stopped)),
      );
      await expectLater(
        engine.start(language: 'en'),
        throwsA(failure(HearingFailureKind.stopped)),
      );
    });
  }, skip: noSpeechData ?? false);
}

Matcher failure(HearingFailureKind kind) =>
    isA<HearingFailure>().having((e) => e.kind, 'kind', kind);
