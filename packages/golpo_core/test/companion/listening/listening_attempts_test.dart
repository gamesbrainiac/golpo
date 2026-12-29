// Why listening failed: one message per cause, one more try after a passing
// failure, and the last attempts without a word of the book (LOC-605).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:sqlite3/common.dart' show SqliteException;
import 'package:test/test.dart';

import '../../support/listening_service_rig.dart';
import '../../support/listening_support.dart' show msPerWord;

const _noon = Duration(minutes: 12);

SpeechWindowFailed _failed([String? system, String? cause]) =>
    SpeechWindowFailed(
      SpeechWindowFailure.failed,
      cause: cause ?? 'SFSpeechErrorDomain 1',
      system: system,
    );

final _facts = SpeechAudioFacts(
  kind: 'mp4',
  codec: 'aach',
  sampleRate: 44100,
  channels: 2,
  read: const Duration(seconds: 15),
);

/// A pause at [_noon]; [prepare] sets the rig up.
Future<ListeningRig> _paused(void Function(ListeningRig rig) prepare) async {
  final rig = await ListeningRig.create();
  await rig.start();
  prepare(rig);
  await rig.pauseAndWait(_noon);
  return rig;
}

ListeningProblem? _problem(ListeningRig rig) =>
    switch (rig.service.state.status) {
      ListeningNotAvailable(:final problem) => problem,
      _ => null,
    };

void main() {
  group('a cause of its own', () {
    test('audio that cannot be read, tried once', () async {
      final rig = await _paused(
        (rig) => rig.recogniser.answer = (_) => SpeechWindowFailed(
          SpeechWindowFailure.audioUnreadable,
          cause: 'open-audio 1685348671',
          system: 'SpeechTranscriber',
          audio: SpeechAudioFacts(kind: 'mp4'),
        ),
      );
      expect(_problem(rig), ListeningProblem.audioUnreadable);
      expect(rig.recogniser.requests, hasLength(1));
      final attempt = rig.attempts.attempts.single;
      expect(attempt.result, ListeningAttemptResult.notAvailable);
      expect(attempt.problem, ListeningProblem.audioUnreadable);
      expect(
        '${attempt.faults.single}',
        'open-audio 1685348671 (SpeechTranscriber)',
      );
      expect(attempt.audio!.kind, 'mp4');
      expect(attempt.words, isNull);
    });

    test('a recognition that fails twice', () async {
      final rig = await _paused(
        (rig) => rig.recogniser.answer = (_) => _failed(),
      );
      expect(_problem(rig), ListeningProblem.recognitionFailed);
      expect(rig.recogniser.requests, hasLength(2));
      expect(rig.attempts.attempts.single.faults, hasLength(2));
    });

    test('a device that is ready and then says it is not', () async {
      final rig = await _paused(
        (rig) =>
            rig.recogniser.answer = (_) =>
                const SpeechWindowFailed(SpeechWindowFailure.notReady),
      );
      expect(_problem(rig), ListeningProblem.recognitionFailed);
      expect(rig.recogniser.requests, hasLength(2));
      expect('${rig.attempts.attempts.single.faults.first}', 'notReady');
    });

    test('a recognition the system ends', () async {
      final rig = await _paused(
        (rig) => rig.recogniser.answer = (_) => const SpeechWindowCancelled(),
      );
      expect(_problem(rig), ListeningProblem.recognitionFailed);
      expect(
        '${rig.attempts.attempts.single.faults.first}',
        'ended-by-the-system',
      );
    });

    test('a text whose chapter cannot be read', () async {
      final rig = await _paused((rig) => rig.readsInstead = (_) => null);
      expect(_problem(rig), ListeningProblem.textUnsearchable);
      expect(
        '${rig.attempts.attempts.single.faults.single}',
        'search text-unreadable',
      );
      expect(rig.attempts.attempts.single.words, greaterThan(20));
    });

    test('a search that throws', () async {
      final rig = await _paused(
        (rig) =>
            rig.beforeSearch = () =>
                throw const FormatException('the words', 'that were heard'),
      );
      expect(_problem(rig), ListeningProblem.textUnsearchable);
      expect(
        '${rig.attempts.attempts.single.faults.single}',
        'search FormatException',
      );
    });

    test('a database error, by its code', () async {
      final rig = await _paused(
        (rig) => rig.beforeSearch = () => throw SqliteException(
          extendedResultCode: 13,
          message: 'the words',
          causingStatement: 'INSERT the title',
        ),
      );
      expect(
        '${rig.attempts.attempts.single.faults.single}',
        'search SqliteException 13',
      );
    });

    test('no result in time says in which step', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      rig.recogniser.answer = null;
      rig.pause(_noon);
      rig.clock.advance(ListeningPolicy.pressDelay);
      final done = rig.service.settled;
      await rig.untilRecognising();
      rig.clock.advance(ListeningPolicy.timeLimit);
      await done;
      final attempt = rig.attempts.attempts.single;
      expect(attempt.problem, ListeningProblem.tooSlow);
      expect('${attempt.faults.single}', 'recognise too-slow');
      expect(attempt.took, ListeningPolicy.timeLimit);
    });
  });

  group('not sure', () {
    test('has its reason and its counts', () async {
      final rig = await _paused((rig) {
        rig.recogniser.answer = (request) => SpeechWindowWords(
          [
            for (var i = 0; i < 30; i++)
              RecognisedWord('nowhere$i', confidence: i.isEven ? 0.4 : 0.8),
          ],
          system: 'SpeechTranscriber',
          audio: _facts,
        );
      });
      final attempt = rig.attempts.attempts.single;
      expect(attempt.result, ListeningAttemptResult.notSure);
      expect(attempt.doubt, ListeningDoubt.notInText);
      expect(attempt.words, 30);
      expect(attempt.confidence, closeTo(0.6, 0.001));
      expect(attempt.system, 'SpeechTranscriber');
      expect(attempt.audio, same(_facts));
      expect(attempt.window, const Duration(seconds: 15));
      expect(attempt.faults, isEmpty);
    });

    test('silence', () async {
      final silent = await _paused((rig) => rig.saysInstead = []);
      expect(silent.attempts.attempts.single.doubt, ListeningDoubt.noWords);
    });

    test('a passage that is told twice', () async {
      final rig = await ListeningRig.create(repeatedChapter: true);
      rig.narrator = (_, ms) => (chapter: 1, from: ms ~/ msPerWord);
      await rig.start();
      await rig.pauseAndWait(_noon);
      final attempt = rig.attempts.attempts.first;
      expect(attempt.doubt, ListeningDoubt.severalPlaces);
      expect(attempt.agreeing, greaterThan(20));
    });
  });

  group('one more try', () {
    test('with another recogniser, and it finds the place', () async {
      final rig = await _paused((rig) {
        rig.recogniser.answer = (request) => request.avoiding == null
            ? _failed('SpeechTranscriber')
            : SpeechWindowWords(
                rig.wordsOf(request),
                system: 'DictationTranscriber',
              );
      });
      expect(rig.service.state.status, isA<ListeningPlaceSure>());
      final [first, second] = rig.recogniser.requests;
      expect(second.avoiding, 'SpeechTranscriber');
      expect(second.location, first.location);
      expect((second.start, second.end), (first.start, first.end));
      final attempt = rig.attempts.attempts.single;
      expect(attempt.result, ListeningAttemptResult.found);
      expect(attempt.system, 'DictationTranscriber');
      expect(attempt.faults, hasLength(1));
    });

    test('not after the listener ended it', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      rig.recogniser.answer = null;
      rig.pause(_noon);
      rig.clock.advance(ListeningPolicy.pressDelay);
      final done = rig.service.settled;
      await rig.untilRecognising();
      rig.seek(const Duration(minutes: 3));
      await done;
      await rig.drain();
      expect(rig.recogniser.requests, hasLength(1));
      expect(rig.attempts.attempts, isEmpty);
    });

    test('ends with the same time limit', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      rig.recogniser.answer = null;
      rig.pause(_noon);
      rig.clock.advance(ListeningPolicy.pressDelay);
      final done = rig.service.settled;
      await rig.untilRecognising();
      rig.clock.advance(const Duration(seconds: 6));
      rig.recogniser.complete(_failed());
      await rig.untilRecognising();
      expect(rig.recogniser.requests, hasLength(2));
      rig.clock.advance(const Duration(seconds: 4));
      await done;
      expect(_problem(rig), ListeningProblem.tooSlow);
      expect(rig.recogniser.cancelled, 1);
    });

    for (final (load, tries) in [
      (const DeviceLoad(), 2),
      (const DeviceLoad(hot: true), 1),
      (const DeviceLoad(lowPower: true), 1),
    ]) {
      test('by itself $tries time(s) with $load', () async {
        final rig = await ListeningRig.create();
        await rig.start();
        rig.recogniser.answer = (_) {
          // The device got hot meanwhile, or no recognition would run at all.
          rig.recogniser.loadNow = load;
          return _failed();
        };
        await rig.pauseAndWait(_noon);
        expect(rig.recogniser.requests, hasLength(tries));
        expect(_problem(rig), ListeningProblem.recognitionFailed);
        expect(rig.attempts.attempts.single.trigger, ListeningTrigger.pause);
      });
    }
  });

  group('the list', () {
    ListeningAttempt attempt(int n) => ListeningAttempt(
      at: DateTime.utc(2026, 1, 1, 0, n),
      trigger: ListeningTrigger.play,
      result: ListeningAttemptResult.notSure,
      window: Duration.zero,
      took: Duration.zero,
    );

    test('keeps the newest 20, tells of changes and can be cleared', () async {
      final log = ListeningAttemptLog();
      final sizes = <int>[];
      final sub = log.changes.listen((a) => sizes.add(a.length));
      for (var i = 0; i < 25; i++) {
        log.add(attempt(i));
      }
      expect(log.attempts.map((a) => a.at.minute), [
        for (var i = 24; i >= 5; i--) i,
      ]);
      log.clear();
      expect(log.attempts, isEmpty);
      await pumpEventQueue();
      expect(sizes.last, 0);
      expect(sizes, hasLength(26));
      await sub.cancel();
    });

    test('has a line for what kept it from recognising, none for what it '
        'left out', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      rig.recogniser.loadNow = const DeviceLoad(hot: true);
      await rig.pauseAndWait(_noon);
      await rig.playAndWait(const Duration(seconds: 3));
      expect(rig.recogniser.requests, isEmpty);
      expect(rig.attempts.attempts, isEmpty);
      rig.recogniser.supportNow = SpeechSupport.needsDownload;
      await rig.pauseAndWait(const Duration(minutes: 15));
      expect(
        rig.attempts.attempts.single.problem,
        ListeningProblem.needsDownload,
      );
      expect(rig.attempts.attempts.single.trigger, ListeningTrigger.pause);
    });

    test('drops whatever is not a name with a number', () {
      for (final text in [
        'She ran home',
        '/books/The Title.m4b',
        r'C:\books',
        'a\nb',
        'x' * 81,
      ]) {
        expect(
          ListeningFault(text, system: text).toString(),
          contains('unclear'),
        );
        expect(
          ListeningFault(text, system: text).toString(),
          isNot(contains(text)),
        );
        final facts = SpeechAudioFacts(kind: text, codec: text);
        expect((facts.kind, facts.codec), (null, null));
      }
      expect(
        technicalCause(
          'open-audio 1; AVFoundationErrorDomain -2 < x 3; '
          'reserve y 4',
        ),
        isNot('unclear'),
      );
    });

    test('never holds a word, a title or a path', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      // Found, not sure, another chapter, and failures that quote the book.
      await rig.pauseAndWait(_noon);
      rig.saysInstead = [for (var i = 0; i < 40; i++) 'secretword$i'];
      await rig.playAndWait(const Duration(minutes: 14));
      rig.saysInstead = null;
      rig.narrator = (c, ms) => (chapter: c + 1, from: ms ~/ msPerWord);
      await rig.pauseAndWait(const Duration(minutes: 15));
      rig.recogniser.answer = (request) =>
          _failed(request.location, 'cannot open ${request.location}');
      await rig.playAndWait(const Duration(minutes: 16));
      rig.recogniser.answer = (r) => SpeechWindowWords(rig.wordsOf(r));
      rig.beforeSearch = () =>
          throw FormatException(rig.searched.last.words.first.text);
      await rig.pauseAndWait(const Duration(minutes: 17));
      expect(rig.attempts.attempts.map((a) => a.result).toSet(), {
        ListeningAttemptResult.found,
        ListeningAttemptResult.notSure,
        ListeningAttemptResult.otherChapter,
        ListeningAttemptResult.notAvailable,
      });

      final said = [
        for (final a in rig.attempts.attempts)
          [
            a.at, a.trigger, a.result, a.window, a.took, a.problem, a.doubt, //
            ...a.faults, a.system, a.words, a.confidence, a.agreeing,
            a.audio?.kind, a.audio?.codec, a.audio?.sampleRate,
            a.audio?.channels, a.audio?.read,
          ].join(' '),
      ].join('\n');
      final secrets = {
        for (final w in rig.searched) ...w.words.map((w) => w.text),
        for (final r in rig.recogniser.requests) r.location,
        '/books', '.mp3', 'C1', //
      };
      expect(secrets.length, greaterThan(100));
      for (final secret in secrets) {
        expect(said, isNot(contains(secret)));
      }
      // And no table has them: they are in memory only.
      expect(
        rig.db.allTables.map((t) => t.actualTableName).join(' '),
        isNot(contains('listening')),
      );
    });
  });
}
