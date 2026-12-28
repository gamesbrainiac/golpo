// The service that joins trigger, recogniser, search and store (LOC-503).
@Timeout(Duration(seconds: 60))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/listening_service_rig.dart';
import '../../support/listening_support.dart' show msPerWord;

const _noon = Duration(minutes: 12);
const _second = Duration(seconds: 1);

Matcher _notAvailable(ListeningProblem problem) =>
    isA<ListeningNotAvailable>().having((s) => s.problem, 'problem', problem);

/// The narrator is [words] ahead of the plain proportion.
void _ahead(ListeningRig rig, int words) =>
    rig.narrator = (chapter, ms) =>
        (chapter: chapter, from: ms ~/ msPerWord + words);

void main() {
  group('a pause', () {
    test('listens once to the 15 seconds before it and stores the '
        'place', () async {
      final rig = await ListeningRig.create();
      _ahead(rig, 800);
      await rig.start();
      expect(await rig.paragraphAt(0, 720000), 119);
      await rig.pauseAndWait(_noon);
      expect(rig.recogniser.requests, hasLength(1));
      final request = rig.recogniser.requests.single;
      expect(request.location, '/books/x/0.mp3');
      expect(request.start, const Duration(minutes: 11, seconds: 45));
      expect(request.end, _noon);
      expect(request.language, 'en');
      expect(await rig.paragraphAt(0, 720000), 159);
      expect(
        rig.service.state.status,
        isA<ListeningPlaceFound>().having((s) => s.requested, 'asked', false),
      );
    });

    test('shorter than a second costs nothing', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      rig.pause(_noon);
      rig.clock.advance(const Duration(milliseconds: 900));
      rig.play();
      rig.clock.advance(const Duration(seconds: 5));
      await rig.drain();
      expect(rig.recogniser.requests, isEmpty);
      expect(rig.clock.pendingTimers, 0);
    });

    test('that finds nothing says nothing', () async {
      final rig = await ListeningRig.create();
      rig.saysInstead = [for (var i = 0; i < 40; i++) 'nowhere$i'];
      await rig.start();
      rig.states.clear();
      await rig.pauseAndWait(_noon);
      expect(rig.recogniser.requests, hasLength(1));
      expect(rig.states, isEmpty);
      expect(await rig.heardCount(), 0);
    });

    test('under the cover, or in a second pause at the same place, runs '
        'nothing', () async {
      final rig = await ListeningRig.create();
      await rig.start(shown: false);
      await rig.pauseAndWait(_noon);
      expect(rig.recogniser.requests, isEmpty);
      rig.saysInstead = [];
      rig.service.textShown = true;
      await rig.service.settled;
      expect(rig.recogniser.requests, hasLength(1));
      rig.play();
      await rig.pauseAndWait(_noon + const Duration(seconds: 14));
      expect(rig.recogniser.requests, hasLength(1));
      rig.play();
      await rig.pauseAndWait(_noon + const Duration(seconds: 16));
      expect(rig.recogniser.requests, hasLength(2));
    });
  });

  group('no work for nothing', () {
    test('while the switch is off nobody is asked anything', () async {
      final rig = await ListeningRig.create();
      final asked = _CountingRecogniser();
      final service = ListeningService(
        bookId: 'x',
        recogniser: asked,
        database: rig.db,
        sleepTimer: () => rig.sleep,
        clock: rig.clock,
      );
      addTearDown(service.dispose);
      service
        ..textChanged(rig.textFacts)
        ..textShown = true;
      rig.service = service;
      rig.play(_noon);
      rig.pause();
      expect(rig.clock.pendingTimers, 0);
      rig.clock.advance(const Duration(minutes: 1));
      await service.findMyPlace();
      await rig.drain();
      expect(asked.calls, isEmpty);
      expect(service.state.status, isA<ListeningIdle>());
    });

    test('no timer while playing, after an answer, or where a pause cannot '
        'listen', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      rig.play(_noon);
      expect(rig.clock.pendingTimers, 0);
      rig.pause();
      expect(rig.clock.pendingTimers, 1);
      rig.clock.advance(_second);
      await rig.service.settled;
      expect(rig.clock.pendingTimers, 0);
      rig.play(const Duration(seconds: 7));
      rig.pause();
      expect(rig.clock.pendingTimers, 0, reason: 'too early in the chapter');
    });

    test('a point of either kind within 60 seconds is enough', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      await rig.pauseAndWait(_noon);
      expect(rig.recogniser.requests, hasLength(1));
      rig.play();
      await rig.pauseAndWait(const Duration(minutes: 12, seconds: 40));
      expect(rig.recogniser.requests, hasLength(1));
      rig.play();
      await rig.pauseAndWait(const Duration(minutes: 13, seconds: 5));
      expect(rig.recogniser.requests, hasLength(2));
      await rig.mark(0, const Duration(minutes: 16), 160);
      rig.play();
      await rig.pauseAndWait(const Duration(minutes: 15, seconds: 30));
      expect(rig.recogniser.requests, hasLength(2));
    });

    for (final load in const [
      DeviceLoad(lowPower: true),
      DeviceLoad(hot: true),
    ]) {
      test('$load: only on request', () async {
        final rig = await ListeningRig.create();
        rig.recogniser.loadNow = load;
        await rig.start();
        await rig.pauseAndWait(_noon);
        expect(rig.recogniser.requests, isEmpty);
        await rig.service.findMyPlace();
        expect(rig.service.state.status, isA<ListeningPlaceFound>());
      });
    }

    test('after a cancel the same seconds are not tried again by '
        'themselves', () async {
      final rig = await ListeningRig.create();
      rig.recogniser.answer = null;
      await rig.start();
      rig.pause(_noon);
      rig.clock.advance(_second);
      await rig.untilRecognising();
      rig.play();
      await rig.pauseAndWait(_noon + const Duration(seconds: 3));
      expect(rig.recogniser.requests, hasLength(1));
    });
  });

  group('the sleep timer', () {
    SleepTimerState running(int seconds) => SleepTimerState(
      status: SleepTimerStatus.running,
      counting: true,
      remaining: Duration(seconds: seconds),
    );
    final expired = SleepTimerState(
      status: SleepTimerStatus.expired,
      resumeUntil: DateTime.utc(2026, 1, 1, 0, 0, 30),
    );

    test('fading or its pause starts nothing, playing on ends that', () async {
      final rig = await ListeningRig.create();
      rig.sleep = running(20);
      await rig.start(at: _noon);
      expect(rig.recogniser.requests, isEmpty, reason: 'the tab, fading');
      rig.sleep = expired;
      await rig.pauseAndWait();
      expect(rig.recogniser.requests, isEmpty, reason: 'the timer paused');
      rig
        ..play()
        ..pause();
      rig.clock.advance(_second);
      await rig.service.settled;
      expect(rig.recogniser.requests, hasLength(1));
    });

    test('with minutes left it does not matter, and a request always '
        'runs', () async {
      final rig = await ListeningRig.create();
      rig.sleep = running(600);
      await rig.start(at: _noon);
      expect(rig.recogniser.requests, hasLength(1));
      rig.sleep = expired;
      rig.pause();
      await rig.service.findMyPlace();
      expect(rig.recogniser.requests, hasLength(2));
    });
  });

  group('opening the tab', () {
    test('listens once, while the book plays on', () async {
      final rig = await ListeningRig.create();
      rig.recogniser.answer = null;
      await rig.start(at: _noon, shown: false);
      rig.service.textShown = true;
      await rig.untilRecognising();
      rig.clock.advance(_second);
      rig.play(_noon + _second);
      expect(rig.recogniser.isRunning, isTrue);
      rig.recogniser.complete(
        SpeechWindowWords(rig.wordsOf(rig.recogniser.requests.single)),
      );
      await rig.service.settled;
      expect(rig.recogniser.requests, hasLength(1));
      expect(await rig.heardCount(), 1);
    });

    test('waits for the text, without a timer', () async {
      final rig = await ListeningRig.create();
      rig.service
        ..enabled = true
        ..textShown = true;
      rig.play(_noon);
      await rig.drain();
      expect(rig.recogniser.requests, isEmpty);
      expect(rig.clock.pendingTimers, 0);
      rig.service.textChanged(rig.textFacts);
      await rig.service.settled;
      expect(rig.recogniser.requests, hasLength(1));
    });

    test('a pause meanwhile starts no second one', () async {
      final rig = await ListeningRig.create();
      rig.recogniser.answer = null;
      await rig.start(at: _noon, shown: false);
      rig.service.textShown = true;
      await rig.untilRecognising();
      rig.pause();
      rig.clock.advance(_second);
      await rig.drain();
      expect(rig.recogniser.requests, hasLength(1));
      expect(rig.recogniser.isRunning, isTrue);
    });
  });

  group('file, chapter and book time', () {
    test('a book of many files', () async {
      const file = Duration(milliseconds: chapterWords * msPerWord);
      final rig = await ListeningRig.create(
        files: [file, file, file, file],
        withChapters: false,
      );
      _ahead(rig, 200);
      await rig.start();
      await rig.pauseAndWait(file * 2 + _noon);
      expect(rig.recogniser.requests.single.location, '/books/x/2.mp3');
      expect(rig.recogniser.requests.single.end, _noon);
      expect(await rig.paragraphAt(2, 720000), 129);
      expect((await rig.heard.pointsFor('x', 2)).single.audioMs, 720000);
    });

    test('one file with chapters', () async {
      const chapter = Duration(milliseconds: chapterWords * msPerWord);
      final rig = await ListeningRig.create();
      _ahead(rig, 200);
      await rig.start();
      await rig.pauseAndWait(chapter * 3 + _noon);
      expect(rig.recogniser.requests.single.location, '/books/x/0.mp3');
      expect(rig.recogniser.requests.single.end, chapter * 3 + _noon);
      expect((await rig.heard.pointsFor('x', 3)).single.audioMs, 720000);
      expect(await rig.paragraphAt(3, 720000), 129);
    });

    test('a chapter that begins in the middle of a file', () async {
      // Chapter 1 runs from 15:00 of file 0 into file 1.
      final rig = await ListeningRig.create(
        textChapters: 3,
        files: const [Duration(minutes: 20), Duration(minutes: 40)],
        chapterStarts: const [
          Duration.zero,
          Duration(minutes: 15),
          Duration(minutes: 40),
        ],
      );
      await rig.start();
      await rig.pauseAndWait(const Duration(minutes: 17));
      final first = rig.recogniser.requests.last;
      expect(first.location, '/books/x/0.mp3');
      expect(first.end, const Duration(minutes: 17));
      rig.play();
      await rig.pauseAndWait(const Duration(minutes: 25));
      final second = rig.recogniser.requests.last;
      expect(second.location, '/books/x/1.mp3');
      expect(second.end, const Duration(minutes: 5));
      expect(
        [
          for (final p in await rig.heard.pointsFor('x', 1))
            (p.audioMs, p.wordOffset),
        ],
        [(120000, 400), (600000, 2000)],
      );
    });

    test('a window that would begin before the chapter hears only the '
        'chapter', () async {
      const chapter = Duration(milliseconds: chapterWords * msPerWord);
      final rig = await ListeningRig.create();
      await rig.start();
      await rig.pauseAndWait(chapter + const Duration(seconds: 10));
      final request = rig.recogniser.requests.single;
      expect(
        (request.start, request.end),
        (chapter, chapter + const Duration(seconds: 10)),
      );
      expect((await rig.heard.pointsFor('x', 1)).single.wordOffset, 33);
      expect(rig.service.state.suggestion, isNull);
    });

    test('a second after the chapter begins there is nothing to hear, and a '
        'request is not sure', () async {
      const chapter = Duration(milliseconds: chapterWords * msPerWord);
      final rig = await ListeningRig.create();
      await rig.start();
      await rig.pauseAndWait(chapter + _second);
      await rig.service.findMyPlace();
      expect(rig.recogniser.requests, isEmpty);
      expect(rig.service.state.status, isA<ListeningNotSure>());
    });
  });

  group('what is heard', () {
    test('a spoken chapter announcement changes nothing', () async {
      final rig = await ListeningRig.create();
      rig.saysInstead =
          ('section 15 of the beacon 2nd reader this is a librivox recording '
                  'all librivox recordings are in the public domain')
              .split(' ');
      await rig.start();
      await rig.pauseAndWait(const Duration(seconds: 25));
      expect(rig.recogniser.requests, hasLength(1));
      expect(await rig.heardCount(), 0);
      expect(rig.service.state.status, isA<ListeningIdle>());
    });

    test('silence is not searched for', () async {
      final rig = await ListeningRig.create();
      rig.saysInstead = [];
      await rig.start();
      rig.pause(_noon);
      await rig.service.findMyPlace();
      expect(rig.searched, isEmpty);
      expect(rig.service.state.status, isA<ListeningNotSure>());
    });

    test('a text in another language is asked for in that language, and its '
        'wrong words are not sure', () async {
      final rig = await ListeningRig.create()
        ..language = 'nl';
      rig.saysInstead =
          ('er was eens een meisje dat elke dag door het grote bos liep om '
                  'haar oude grootmoeder een mand met brood te brengen')
              .split(' ');
      await rig.start();
      rig.pause(_noon);
      await rig.service.findMyPlace();
      expect(rig.recogniser.requests.single.language, 'nl');
      expect(rig.service.state.status, isA<ListeningNotSure>());
      expect(await rig.heardCount(), 0);
    });

    test('a language the device does not know: no recognition, and the state '
        'says so before anybody asks', () async {
      final rig = await ListeningRig.create();
      rig.recogniser.supportNow = SpeechSupport.languageUnsupported;
      await rig.start(at: _noon);
      expect(rig.recogniser.requests, isEmpty);
      expect(rig.service.state.blocked, ListeningProblem.languageUnsupported);
      expect(rig.service.state.status, isA<ListeningIdle>());
    });

    test('each thing that is missing is named on request only', () async {
      for (final (support, problem) in const [
        (SpeechSupport.needsDownload, ListeningProblem.needsDownload),
        (SpeechSupport.needsPermission, ListeningProblem.needsPermission),
        (SpeechSupport.permissionRefused, ListeningProblem.permissionRefused),
        (SpeechSupport.deviceUnsupported, ListeningProblem.deviceUnsupported),
      ]) {
        final rig = await ListeningRig.create();
        rig.recogniser.supportNow = support;
        await rig.start();
        await rig.pauseAndWait(_noon);
        expect(rig.service.state.status, isA<ListeningIdle>());
        await rig.service.findMyPlace();
        expect(rig.service.state.status, _notAvailable(problem));
        expect(rig.recogniser.requests, isEmpty);
        expect(rig.recogniser.prepared, isEmpty, reason: 'never by itself');
      }
    });
  });

  group('the audio', () {
    test('of a partly downloaded book is heard only where it is '
        'complete', () async {
      const file = Duration(milliseconds: chapterWords * msPerWord);
      final rig = await ListeningRig.create(
        files: [file, file, file, file],
        withChapters: false,
      );
      await rig.start();
      rig.filesOnDevice({0, 1});
      await rig.pauseAndWait(file * 2 + _noon);
      await rig.service.findMyPlace();
      expect(rig.recogniser.requests, isEmpty);
      expect(
        rig.service.state.status,
        _notAvailable(ListeningProblem.audioNotOnDevice),
      );
      rig.play();
      await rig.pauseAndWait(file + _noon);
      expect(rig.recogniser.requests, hasLength(1));
      expect(await rig.heardCount(), 1);
    });

    test('that has gone is named on request', () async {
      final rig = await ListeningRig.create();
      rig.recogniser.answer = (_) =>
          const SpeechWindowFailed(SpeechWindowFailure.audioNotOnDevice);
      await rig.start();
      rig.pause(_noon);
      await rig.service.findMyPlace();
      expect(
        rig.service.state.status,
        _notAvailable(ListeningProblem.audioNotOnDevice),
      );
    });

    test(
      'that failed: the log gets the cause, the listener does not',
      () async {
        final rig = await ListeningRig.create();
        rig.recogniser.answer = (_) => const SpeechWindowFailed(
          SpeechWindowFailure.failed,
          cause: 'SFSpeechErrorDomain 1',
          system: 'DictationTranscriber',
        );
        await rig.start();
        rig.pause(_noon);
        await rig.service.findMyPlace();
        expect(
          rig.service.state.status,
          _notAvailable(ListeningProblem.recognitionFailed),
        );
        // Once for each of the two tries.
        expect(
          rig.problems,
          List.filled(
            2,
            'Listening: SpeechWindowFailed(failed, SFSpeechErrorDomain 1, '
            'DictationTranscriber)',
          ),
        );
      },
    );

    test('that began too slowly is not tried again by itself, and the listener '
        'who asked can', () async {
      final rig = await ListeningRig.create();
      final works = rig.recogniser.answer;
      rig.recogniser.answer = (_) => const SpeechWindowFailed(
        SpeechWindowFailure.notStarted,
        cause: 'pipe-not-read',
      );
      await rig.start();
      await rig.pauseAndWait(_noon);
      expect(rig.recogniser.requests, hasLength(1));
      expect(rig.service.state.status, isA<ListeningIdle>());
      expect(rig.service.state.blocked, isNull);
      await rig.service.findMyPlace();
      expect(rig.recogniser.requests, hasLength(2));
      expect(
        rig.service.state.status,
        _notAvailable(ListeningProblem.recognitionFailed),
      );
      rig.recogniser.answer = works;
      await rig.service.findMyPlace();
      expect(rig.service.state.status, isA<ListeningPlaceFound>());
    });

    test('of a file with an uncertain clock is asked for once a session, and '
        'the next file still works', () async {
      const file = Duration(milliseconds: chapterWords * msPerWord);
      final rig = await ListeningRig.create(
        files: [file, file, file, file],
        withChapters: false,
      );
      rig.recogniser.unreliableFiles.add('/books/x/0.mp3');
      await rig.start();
      await rig.pauseAndWait(_noon);
      expect(rig.recogniser.requests, hasLength(1));
      expect(rig.service.state.status, isA<ListeningIdle>());
      rig.play();
      await rig.pauseAndWait(const Duration(minutes: 16));
      await rig.service.findMyPlace();
      expect(rig.recogniser.requests, hasLength(1));
      expect(
        rig.service.state.status,
        _notAvailable(ListeningProblem.fileUnsuitable),
      );
      await rig.reopen();
      await rig.start(at: const Duration(minutes: 5));
      expect(rig.recogniser.requests, hasLength(1));
      await rig.pauseAndWait(file + _noon);
      expect(rig.recogniser.requests, hasLength(2));
      expect(await rig.heardCount(), 1);
    });
  });

  group('a cancel', () {
    final ways = <String, void Function(ListeningRig rig)>{
      'playing on': (rig) => rig.play(),
      'a seek': (rig) => rig.seek(const Duration(minutes: 3)),
      'another book': (rig) => rig.openAnotherBook(),
      'the switch': (rig) => rig.service.enabled = false,
      'the background': (rig) => rig.service.foreground = false,
      'the cover': (rig) => rig.service.textShown = false,
      'the text going': (rig) => rig.service.textChanged(null),
      'another match': (rig) {
        rig.matches = const FollowMatches([1, 2, 3, null]);
        rig.service.textChanged(rig.textFacts);
      },
    };
    for (final MapEntry(key: name, value: act) in ways.entries) {
      test('by $name: in the second after the pause', () async {
        final rig = await ListeningRig.create();
        await rig.start();
        rig.pause(_noon);
        act(rig);
        rig.clock.advance(const Duration(seconds: 2));
        await rig.drain();
        // A match that changes before anything is heard is no reason to leave
        // the pause out: the new one is used.
        final goesOn = name == 'another match';
        expect(rig.recogniser.requests, hasLength(goesOn ? 1 : 0));
        expect(rig.clock.pendingTimers, 0);
      });

      test('by $name: while the device is asked', () async {
        final rig = await ListeningRig.create();
        await rig.start();
        rig.pause(_noon);
        rig.clock.advance(_second);
        expect(rig.service.isListening, isTrue);
        act(rig);
        await rig.drain();
        expect(rig.recogniser.requests, isEmpty);
        expect(await rig.heardCount(), 0);
        expect(rig.clock.pendingTimers, 0);
      });

      test('by $name: while it recognises, and the late answer', () async {
        final rig = await ListeningRig.create();
        final late = _LateRecogniser();
        await rig.reopenWith(late);
        await rig.start();
        rig.pause(_noon);
        rig.clock.advance(_second);
        while (late.request == null) {
          await Future<void>.delayed(Duration.zero);
        }
        rig.states.clear();
        act(rig);
        expect(late.cancels, 1);
        expect(rig.service.isListening, isFalse);
        late.answer.complete(SpeechWindowWords(rig.wordsOf(late.request!)));
        await rig.drain();
        expect(rig.searched, isEmpty);
        expect(await rig.heardCount(), 0);
        expect(
          rig.states.map((s) => s.status),
          everyElement(isA<ListeningIdle>()),
        );
        expect(rig.clock.pendingTimers, 0);
      });

      test('by $name: while it searches', () async {
        final rig = await ListeningRig.create();
        rig.searchGate = Completer();
        await rig.start();
        rig.pause(_noon);
        rig.clock.advance(_second);
        while (rig.searched.isEmpty) {
          await Future<void>.delayed(Duration.zero);
        }
        act(rig);
        await rig.drain();
        expect(rig.searchesCancelled, 1);
        rig.searchGate!.complete();
        await rig.drain();
        expect(rig.results.single, isA<ListeningFound>());
        expect(await rig.heardCount(), 0);
      });

      test('by $name: while the place is being stored', () async {
        final rig = await ListeningRig.create();
        rig.searchGate = Completer();
        await rig.start();
        rig.pause(_noon);
        rig.clock.advance(_second);
        while (rig.searched.isEmpty) {
          await Future<void>.delayed(Duration.zero);
        }
        // The library is busy, so the service gets as far as storing.
        final hold = Completer<void>();
        final busy = rig.db.transaction(() => hold.future);
        rig.searchGate!.complete();
        await rig.drain();
        expect(rig.results.single, isA<ListeningFound>());
        expect(rig.service.isListening, isTrue);
        act(rig);
        hold.complete();
        await busy;
        await rig.service.settled;
        await rig.drain();
        expect(await rig.heardCount(), 0);
      });
    }

    test('after 10 seconds, with an answer for who asked', () async {
      final rig = await ListeningRig.create();
      rig.recogniser.answer = null;
      await rig.start();
      rig.pause(_noon);
      final done = rig.service.findMyPlace();
      await rig.untilRecognising();
      expect(rig.service.state.status, isA<ListeningNow>());
      rig.clock.advance(const Duration(milliseconds: 9999));
      expect(rig.recogniser.isRunning, isTrue);
      rig.clock.advance(const Duration(milliseconds: 1));
      await done;
      expect(rig.recogniser.cancelled, 1);
      expect(rig.service.state.status, _notAvailable(ListeningProblem.tooSlow));
      expect(rig.clock.pendingTimers, 0);
    });

    test('the limit is long enough for the pace of Android', () {
      const fast = SpeechWindowRequest.usualLength;
      expect(
        ListeningPolicy.timeLimitAndroid,
        greaterThan(fast * (4 / 3) + const Duration(seconds: 4)),
      );
    });

    test('of a pause by the same 10 seconds says nothing', () async {
      final rig = await ListeningRig.create();
      rig.recogniser.answer = null;
      await rig.start();
      rig.pause(_noon);
      rig.clock.advance(_second);
      await rig.untilRecognising();
      rig.clock.advance(const Duration(seconds: 10));
      await rig.service.settled;
      expect(rig.recogniser.cancelled, 1);
      expect(rig.service.state.status, isA<ListeningIdle>());
    });
  });

  group('"Find my place"', () {
    test('goes on when the listener plays on', () async {
      final rig = await ListeningRig.create();
      rig.recogniser.answer = null;
      await rig.start();
      rig.pause(_noon);
      final done = rig.service.findMyPlace();
      await rig.untilRecognising();
      rig.play();
      rig.recogniser.complete(
        SpeechWindowWords(rig.wordsOf(rig.recogniser.requests.single)),
      );
      await done;
      expect(rig.service.state.status, isA<ListeningPlaceFound>());
    });

    test('replaces an automatic one, and a second tap waits for the '
        'first', () async {
      final rig = await ListeningRig.create();
      rig.recogniser.answer = null;
      await rig.start();
      rig.pause(_noon);
      rig.clock.advance(_second);
      await rig.untilRecognising();
      final first = rig.service.findMyPlace();
      final second = rig.service.findMyPlace();
      expect(rig.recogniser.cancelled, 1);
      await rig.untilRecognising();
      rig.recogniser.complete(
        SpeechWindowWords(rig.wordsOf(rig.recogniser.requests.last)),
      );
      await Future.wait([first, second]);
      expect(rig.recogniser.requests, hasLength(2));
      expect(rig.service.state.status, isA<ListeningPlaceFound>());
    });

    test('in a book without chapters names the whole-book switch, and works '
        'with it', () async {
      final rig = await ListeningRig.create(withChapters: false);
      await rig.start();
      rig.narrator = (_, ms) => (
        chapter: ms ~/ msPerWord ~/ chapterWords,
        from: ms ~/ msPerWord % chapterWords,
      );
      rig.pause(_noon);
      await rig.service.findMyPlace();
      expect(
        rig.service.state.status,
        _notAvailable(ListeningProblem.wholeBookOff),
      );
      expect(rig.recogniser.requests, isEmpty);
      await WholeBookEstimateStore(rig.db).set('x', on: true);
      await rig.service.findMyPlace();
      expect(rig.service.state.status, isA<ListeningPlaceFound>());
      expect((await rig.heard.pointsFor('x', 0)).single.wordOffset, 2400);
    });

    test('says that something failed, without what it was about', () async {
      final rig = await ListeningRig.create();
      rig.recogniser.answer = null;
      await rig.reopenWith(_ThrowingRecogniser());
      await rig.start();
      rig.pause(_noon);
      await rig.service.findMyPlace();
      expect(
        rig.service.state.status,
        _notAvailable(ListeningProblem.recognitionFailed),
      );
      expect(rig.problems, ['Listening failed (FormatException)']);
    });
  });

  group('points', () {
    test('of the listener win, also when made while it listens', () async {
      final rig = await ListeningRig.create();
      rig.searchGate = Completer();
      await rig.start();
      rig.pause(_noon);
      final done = rig.service.findMyPlace();
      while (rig.searched.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      await rig.mark(0, const Duration(minutes: 11), 150);
      rig.searchGate!.complete();
      await done;
      expect(
        rig.service.state.status,
        _notAvailable(ListeningProblem.ownPointStays),
      );
      expect(await rig.heardCount(), 0);
      expect(await rig.own.pointsFor('x', 0), hasLength(1));
    });

    test('of two recognitions that contradict each other the newer '
        'stays', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      await rig.pauseAndWait(_noon);
      expect((await rig.heard.pointsFor('x', 0)).single.wordOffset, 2400);
      _ahead(rig, -300);
      await rig.service.findMyPlace();
      expect((await rig.heard.pointsFor('x', 0)).single.wordOffset, 2100);
    });

    test('a place says where it is, and whether it is a new one', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      await rig.pauseAndWait(_noon);
      for (final changed in [true, false]) {
        final found = rig.service.state.status as ListeningPlaceFound;
        expect(found.changed, changed);
        expect(found.requested, !changed);
        final point = (await rig.heard.pointsFor('x', 0)).single;
        expect(found.place, (
          chapter: 0,
          block: point.textBlock,
          word: point.wordOffset,
        ));
        if (changed) await rig.service.findMyPlace();
      }
      expect(await rig.heardCount(), 1);
    });

    test('stay when the switch goes off', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      await rig.pauseAndWait(_noon);
      rig.service.enabled = false;
      expect(await rig.heardCount(), 1);
      expect(rig.service.state.status, isA<ListeningIdle>());
    });
  });

  group('the answer goes', () {
    test('when the audio is 30 seconds away, not before', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      await rig.pauseAndWait(_noon);
      rig.play();
      rig.clock.advance(const Duration(seconds: 29));
      rig.play(_noon + const Duration(seconds: 29));
      expect(rig.service.state.status, isA<ListeningPlaceFound>());
      rig.clock.advance(const Duration(seconds: 2));
      rig.play(_noon + const Duration(seconds: 31));
      expect(rig.service.state.status, isA<ListeningIdle>());
    });

    test('with a seek and with the cover', () async {
      final rig = await ListeningRig.create();
      await rig.start();
      await rig.pauseAndWait(_noon);
      rig.seek(_noon + const Duration(seconds: 10));
      expect(rig.service.state.status, isA<ListeningIdle>());
      rig.seek(const Duration(minutes: 5));
      await rig.service.findMyPlace();
      expect(rig.service.state.status, isA<ListeningPlaceFound>());
      rig.service.textShown = false;
      expect(rig.service.state.status, isA<ListeningIdle>());
    });
  });

  group('another chapter', () {
    Future<ListeningRig> heardNext({
      bool weak = false,
      Duration at = _noon,
      List<int?>? matches,
    }) async {
      final rig = await ListeningRig.create(matches: matches);
      rig.narrator = (chapter, ms) =>
          (chapter: chapter + 1, from: ms ~/ msPerWord);
      if (weak) {
        rig.recogniser.answer = (request) => SpeechWindowWords([
          for (final (i, w) in rig.wordsOf(request).indexed)
            i % 3 == 0
                ? RecognisedWord('garbled', startMs: w.startMs, endMs: w.endMs)
                : w,
        ]);
      }
      await rig.start();
      await rig.pauseAndWait(at);
      return rig;
    }

    test('is offered, and nothing is changed', () async {
      final rig = await heardNext();
      final offered = rig.service.state.suggestion!;
      expect((offered.audioChapter, offered.textChapter), (0, 1));
      expect((offered.wordOffset, offered.audioMs), (2400, 720000));
      expect(await rig.heardCount(), 0);
      expect(rig.service.state.status, isA<ListeningIdle>());
    });

    test('is offered for an audio chapter without a match, on '
        'request', () async {
      final rig = await heardNext(matches: [null, 1, 2, 3]);
      expect(rig.recogniser.requests, isEmpty, reason: 'no estimate');
      await rig.service.findMyPlace();
      expect(rig.service.state.suggestion!.textChapter, 1);
    });

    test('is not offered when the same words stand in a third chapter '
        'too', () async {
      final rig = await ListeningRig.create(repeatedChapter: true);
      rig.narrator = (_, ms) => (chapter: 1, from: ms ~/ msPerWord);
      await rig.start();
      await rig.pauseAndWait(_noon);
      expect(rig.results.first, isA<ListeningFound>());
      expect(rig.results.last, isA<ListeningUnsure>());
      expect(rig.service.state.suggestion, isNull);
    });

    test('is not offered for a weak hit', () async {
      final rig = await heardNext(weak: true);
      expect(
        rig.results.single,
        isA<ListeningFound>().having((r) => r.chapter, 'chapter', 1),
      );
      expect(rig.service.state.suggestion, isNull);
    });

    test('is not offered near the ends of the chapter, where its mark may be '
        'off', () async {
      for (final at in const [
        Duration(seconds: 40),
        Duration(minutes: 19, seconds: 35),
      ]) {
        final rig = await heardNext(at: at);
        expect(rig.results.single, isA<ListeningFound>());
        expect(rig.service.state.suggestion, isNull);
      }
    });

    test('refused stays away for this chapter', () async {
      final rig = await heardNext();
      rig.service.refuseSuggestion();
      expect(rig.service.state.suggestion, isNull);
      rig.play();
      await rig.pauseAndWait(const Duration(minutes: 15));
      expect(rig.recogniser.requests, hasLength(2));
      expect(rig.service.state.suggestion, isNull);
      await rig.service.findMyPlace();
      expect(rig.service.state.status, isA<ListeningNotSure>());
    });

    test('accepted stores the place for the new match', () async {
      final rig = await heardNext();
      final offered = rig.service.state.suggestion!;
      rig.matches = const FollowMatches([1, 2, 3, null]);
      rig.service.textChanged(rig.textFacts);
      expect(rig.service.state.suggestion, isNull);
      await rig.service.suggestionMatched(offered);
      expect(await rig.paragraphAt(0, 720000), 119);
      expect(await rig.heardCount(), 1);
    });

    test('goes when the audio enters the next chapter', () async {
      final rig = await heardNext();
      rig.play(const Duration(minutes: 21));
      expect(rig.service.state.suggestion, isNull);
    });
  });

  test('no recognised word is in a log, a state or a description', () async {
    final rig = await ListeningRig.create();
    final printed = <String>[];
    await runZoned(
      () async {
        await rig.start();
        await rig.pauseAndWait(_noon);
        rig.saysInstead = [for (var i = 0; i < 40; i++) 'secretword$i'];
        await rig.service.findMyPlace();
        rig.saysInstead = null;
        rig.narrator = (c, ms) => (chapter: c + 1, from: ms ~/ msPerWord);
        rig.play();
        await rig.pauseAndWait(const Duration(minutes: 15));
      },
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => printed.add(line),
      ),
    );
    // The last one twice: another chapter is looked up in the whole text.
    expect(rig.searched, hasLength(4));
    final words = {for (final w in rig.searched) ...w.words.map((w) => w.text)};
    final said = [
      ...printed,
      ...rig.problems,
      for (final s in rig.states) '$s ${s.status} ${s.suggestion}',
      for (final w in rig.searched) '$w ${w.words}',
      for (final r in rig.results) '$r',
      for (final r in rig.recogniser.requests) '$r',
      for (final t in rig.db.allTables)
        '${await rig.db.customSelect('SELECT * FROM ${t.actualTableName}').get().then((rows) => rows.map((r) => r.data))}',
    ].join('\n');
    for (final word in words) {
      expect(said, isNot(contains(word)));
    }
  });
}

/// Records every call.
final class _CountingRecogniser implements SpeechWindowRecogniser {
  final List<String> calls = [];

  @override
  Object? noSuchMethod(Invocation invocation) {
    calls.add('${invocation.memberName}');
    return super.noSuchMethod(invocation);
  }
}

/// Answers although it was cancelled, as a native side might.
final class _LateRecogniser extends _Ready {
  SpeechWindowRequest? request;
  int cancels = 0;
  final Completer<SpeechWindowResult> answer = Completer();

  @override
  Future<SpeechWindowResult> recognise(SpeechWindowRequest request) {
    this.request = request;
    return answer.future;
  }

  @override
  Future<void> cancel() async => cancels++;
}

final class _ThrowingRecogniser extends _Ready {
  @override
  Future<SpeechWindowResult> recognise(SpeechWindowRequest request) async =>
      throw const FormatException('bad', 'the words that were heard');

  @override
  Future<void> cancel() async {}
}

abstract class _Ready implements SpeechWindowRecogniser {
  @override
  Future<SpeechSupport> support(String language) async => SpeechSupport.ready;

  @override
  Future<SpeechSupport> prepare(
    String language, {
    Set<String> languagesInUse = const {},
    bool mayAskForMicrophone = false,
  }) async => SpeechSupport.ready;

  @override
  Future<DeviceLoad> load() async => const DeviceLoad();
}
