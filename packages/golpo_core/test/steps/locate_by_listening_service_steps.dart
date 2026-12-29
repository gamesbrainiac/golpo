/// Steps of `features/locate-by-listening/` about when Golpo listens and what
/// a result changes: the real service, search and library, with the device's
/// recognition as a fake that hears what the narrator says at the asked
/// seconds of the asked file.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/listening_service_rig.dart';
import '../support/listening_support.dart' show msPerWord;
import 'registry.dart';

const _noon = Duration(minutes: 12);
const _pause = ListeningPolicy.pressDelay;

Future<ListeningRig> _rig(ScenarioContext ctx) async =>
    ctx.state['listening.rig'] as ListeningRig? ??
    (ctx.state['listening.rig'] = await ListeningRig.create());

/// The Text tab shows and the book plays, with the switch on.
Future<ListeningRig> _started(ScenarioContext ctx) async {
  final rig = await _rig(ctx);
  if (ctx.state['listening.started'] == null) {
    ctx.state['listening.started'] = true;
    await rig.start();
  }
  return rig;
}

/// A recognition that a pause at 12:00 started and that has not answered.
Future<void> _recognitionRuns(ScenarioContext ctx) async {
  final rig = await _started(ctx);
  rig.recogniser.answer = null;
  rig.pause(_noon);
  rig.clock.advance(_pause);
  await rig.untilRecognising();
}

/// The device answers after all: a late answer.
Future<void> _lateAnswer(ListeningRig rig) async {
  rig.recogniser.complete(
    SpeechWindowWords(rig.wordsOf(rig.recogniser.requests.last)),
  );
  await rig.drain();
}

/// Registers the steps.
void registerLocateByListeningServiceSteps(StepRegistry registry) {
  registry
    // The end of a chapter.
    ..define(
      'the narrator says the last words of a chapter 26 seconds before its '
      'audio ends, notes that are not read follow in the text, and a place was '
      'found 2 minutes earlier',
      (ctx, args) async {
        final rig = ctx.state['listening.rig'] = await ListeningRig.ending();
        ctx.state['listening.started'] = true;
        await rig.start();
        await rig.pauseAndWait(Duration(milliseconds: endingSaidMs - 120000));
        rig.play();
        expect(await rig.heardCount(), 1);
      },
    )
    ..define('the listener pauses there', (ctx, args) async {
      final rig = await _rig(ctx);
      await rig.pauseAndWait(Duration(milliseconds: endingSaidMs));
      expect(await rig.heardCount(), 2);
    })
    ..define(
      'the estimate is at the last word that was said and stays there until '
      'the audio chapter ends',
      (ctx, args) async {
        final estimate = await (await _rig(ctx)).estimate(0);
        for (final after in [0, 1000, endingTailMs]) {
          final at = estimate.at(endingSaidMs + after)!;
          expect(at.word, endingSaidMs ~/ msPerWord);
          expect(at.blockFraction, 1);
        }
      },
    )
    // Cancelling.
    ..define('a recognition is running', (ctx, args) => _recognitionRuns(ctx))
    ..define(
      'a recognition that a pause started',
      (ctx, args) => _recognitionRuns(ctx),
    )
    ..define('the listener switches the feature off', (ctx, args) async {
      (await _rig(ctx)).service.enabled = false;
    })
    ..define('the recognition is cancelled and no place is stored', (
      ctx,
      args,
    ) async {
      final rig = await _rig(ctx);
      expect(rig.recogniser.cancelled, 1);
      expect(rig.service.isListening, isFalse);
      await _lateAnswer(rig);
      expect(await rig.heardCount(), 0);
    })
    ..define('the listener leaves the app or the screen goes off', (
      ctx,
      args,
    ) async {
      (await _rig(ctx)).service.foreground = false;
    })
    ..define('the listener seeks or opens another book', (ctx, args) async {
      final acts = <void Function(ListeningRig rig)>[
        (rig) => rig.seek(const Duration(minutes: 3)),
        (rig) => rig.openAnotherBook(),
      ];
      // Each has a recognition of its own; the Then looks at the last one.
      for (final (i, act) in acts.indexed) {
        if (i > 0) {
          ctx.state
            ..remove('listening.rig')
            ..remove('listening.started');
          await _recognitionRuns(ctx);
        }
        final rig = await _rig(ctx);
        act(rig);
        if (i < acts.length - 1) await _expectCancelled(rig);
      }
    })
    ..define(
      'the recognition is cancelled and nothing changes',
      (ctx, args) async => _expectCancelled(await _rig(ctx)),
    )
    ..define('the listener plays on before it has an answer', (
      ctx,
      args,
    ) async {
      final rig = await _rig(ctx);
      rig.play();
      rig.clock.advance(const Duration(seconds: 3));
      rig.play(_noon + const Duration(seconds: 3));
      expect(rig.recogniser.isRunning, isTrue);
    })
    ..define(
      'it goes on, no second one starts beside it, and the place is found',
      (ctx, args) async {
        final rig = await _rig(ctx);
        await _lateAnswer(rig);
        await rig.service.settled;
        expect(rig.recogniser.cancelled, 0);
        expect(rig.recogniser.requests, hasLength(1));
        final point = (await rig.heard.pointsFor('x', 0)).single;
        expect(point.audioMs, _noon.inMilliseconds);
        expect(_isSure(rig, changed: true), isTrue);
      },
    )
    ..define('the book plays and the Text tab is showing', (ctx, args) async {
      (await _started(ctx)).play(_noon);
    })
    ..define(
      'the listener presses pause and play several times within a second each',
      (ctx, args) async {
        final rig = await _rig(ctx);
        for (var i = 0; i < 4; i++) {
          rig.pause();
          rig.clock.advance(const Duration(milliseconds: 600));
          rig.play();
          rig.clock.advance(const Duration(milliseconds: 600));
        }
        expect(rig.recogniser.requests, isEmpty);
      },
    )
    ..define('one recognition runs, after the last press', (ctx, args) async {
      final rig = await _rig(ctx);
      // The second alone first: a minute in one step would also pass the
      // recognition's own time limit before it could ask the recogniser.
      rig.clock.advance(_pause);
      await rig.service.settled;
      expect(rig.recogniser.requests, hasLength(1));
      rig.clock.advance(const Duration(minutes: 1));
      await rig.service.settled;
      expect(rig.recogniser.requests, hasLength(1));
      expect(rig.attempts.attempts.single.trigger, ListeningTrigger.play);
    })
    // The window.
    ..define('a book paused at 12:00 of a chapter', (ctx, args) async {
      final rig = await _started(ctx);
      // The third chapter, so that chapter, file and book time differ.
      rig.pause(rig.timeline.chapters[2].start + _noon);
    })
    ..define('Golpo listens', (ctx, args) async {
      final rig = await _rig(ctx);
      rig.clock.advance(_pause);
      await rig.service.settled;
    })
    ..define(
      "the audio given to the system is 11:45 to 12:00 of that book's file",
      (ctx, args) async {
        final rig = await _rig(ctx);
        final request = rig.recogniser.requests.single;
        final chapter = rig.timeline.chapters[2].start;
        expect(request.location, '/books/x/0.mp3');
        expect(
          request.start - chapter,
          const Duration(minutes: 11, seconds: 45),
        );
        expect(request.end - chapter, _noon);
      },
    )
    ..define('the device is offline and the language data is installed', (
      ctx,
      args,
    ) async {
      final rig = await _started(ctx);
      // The port has no network to lose; ready means the data is installed.
      expect(rig.recogniser.supportNow, SpeechSupport.ready);
    })
    ..define('the place is found as when online', (ctx, args) async {
      final rig = await _rig(ctx);
      expect(_isSure(rig, changed: true), isTrue);
      expect(rig.recogniser.prepared, isEmpty, reason: 'nothing is loaded');
      expect(await rig.heardCount(), 1);
    })
    // Privacy.
    ..define('a recognition ends, with or without a result', (ctx, args) async {
      final rig = await _started(ctx);
      await rig.pauseAndWait(_noon);
      expect(_isSure(rig, changed: true), isTrue);
      rig.saysInstead = [for (var i = 0; i < 40; i++) 'neverwritten$i'];
      await rig.playAndWait(const Duration(minutes: 14));
      expect(rig.service.state.status, isA<ListeningNotSure>());
    })
    ..define(
      'neither the audio window nor the recognised words are in the database, the logs, a backup or a file',
      (ctx, args) async {
        final rig = await _rig(ctx);
        final words = {
          for (final w in rig.searched) ...w.words.map((w) => w.text),
        };
        expect(words.length, greaterThan(50));
        final kept = [
          ...rig.problems,
          for (final s in rig.states) '$s ${s.status}',
          for (final table in rig.db.allTables)
            for (final row
                in await rig.db
                    .customSelect('SELECT * FROM ${table.actualTableName}')
                    .get())
              '${row.data}',
          String.fromCharCodes(await rig.device.export()),
        ].join('\n');
        for (final word in words) {
          expect(kept, isNot(contains(word)));
        }
        // The audio never reaches Dart: a request names a file and seconds,
        // and the answer has words only.
      },
    )
    // Audio that is not there.
    ..define(
      'the part of the book before the position is not downloaded or its file is missing',
      (ctx, args) async {
        final rig = await _started(ctx);
        rig.filesOnDevice({});
      },
    )
    ..define('Golpo would listen', (ctx, args) async {
      await (await _rig(ctx)).pauseAndWait(_noon);
    })
    ..define(
      'no recognition starts, and the last attempts say that this part is not on the device',
      (ctx, args) async {
        final rig = await _rig(ctx);
        expect(rig.recogniser.requests, isEmpty);
        expect(
          rig.attempts.attempts.single.problem,
          ListeningProblem.audioNotOnDevice,
        );
        // The library believes the file is there, and it is gone.
        rig
          ..filesOnDevice({0})
          ..recogniser.answer = (_) =>
              const SpeechWindowFailed(SpeechWindowFailure.audioNotOnDevice);
        await rig.playAndWait(const Duration(minutes: 14));
        expect(rig.recogniser.requests, hasLength(1));
        expect(rig.attempts.attempts, hasLength(2));
        expect(
          rig.attempts.attempts.first.problem,
          ListeningProblem.audioNotOnDevice,
        );
        expect(await rig.heardCount(), 0);
      },
    )
    // When it does not listen.
    ..define(
      'the sleep timer is fading the sound or has just paused the book',
      (ctx, args) async {
        (await _rig(ctx)).sleep = const SleepTimerState(
          status: SleepTimerStatus.running,
          counting: true,
          remaining: Duration(seconds: 20),
        );
      },
    )
    ..define('the Text tab is showing', (ctx, args) async {
      final rig = await _rig(ctx);
      await rig.start(at: _noon);
      expect(rig.recogniser.requests, isEmpty, reason: 'while fading');
      rig.sleep = SleepTimerState(
        status: SleepTimerStatus.expired,
        resumeUntil: DateTime.utc(2026),
      );
      await rig.pauseAndWait();
      // Opened again after the pause.
      rig.service
        ..textShown = false
        ..textShown = true;
      await rig.service.settled;
    })
    ..define('no recognition starts', (ctx, args) async {
      expect((await _rig(ctx)).recogniser.requests, isEmpty);
    })
    ..define('a place was found at 12:00 of the chapter', (ctx, args) async {
      final rig = await _started(ctx);
      await rig.pauseAndWait(_noon);
      expect(await rig.heardCount(), 1);
      rig.recogniser.requests.clear();
      rig.play();
    })
    ..define('the listener pauses at 12:40', (ctx, args) async {
      await (await _rig(ctx))
          .pauseAndWait(const Duration(minutes: 12, seconds: 40));
    })
    ..define(
      'a recognition at 12:00 was cancelled because the listener left the app',
      (ctx, args) async {
        await _recognitionRuns(ctx);
        final rig = await _rig(ctx);
        rig.service.foreground = false;
        await _expectCancelled(rig);
        rig.service.foreground = true;
        rig
          ..play()
          ..recogniser.requests.clear();
      },
    )
    ..define('the listener pauses at 12:05', (ctx, args) async {
      await (await _rig(ctx))
          .pauseAndWait(const Duration(minutes: 12, seconds: 5));
    })
    ..define(
      'a book of several files, and the device cannot tell where in the first one the player is',
      (ctx, args) async {
        const file = Duration(milliseconds: chapterWords * msPerWord);
        ctx.state['listening.rig'] = await ListeningRig.create(
          files: [file, file, file, file],
          withChapters: false,
        );
        (await _started(ctx)).recogniser.unreliableFiles.add('/books/x/0.mp3');
      },
    )
    ..define(
      'the listener pauses twice in the first file and once in the second',
      (ctx, args) async {
        final rig = await _rig(ctx);
        await rig.pauseAndWait(_noon);
        rig.play();
        await rig.pauseAndWait(const Duration(minutes: 16));
        rig.play();
        await rig.pauseAndWait(rig.timeline.fileStart(1) + _noon);
      },
    )
    ..define(
      'the device was asked once for the first file, and the place in the second is found',
      (ctx, args) async {
        final rig = await _rig(ctx);
        expect(
          [for (final r in rig.recogniser.requests) r.location],
          ['/books/x/0.mp3', '/books/x/1.mp3'],
        );
        expect(await rig.heard.pointsFor('x', 0), isEmpty);
        expect(await rig.heard.pointsFor('x', 1), hasLength(1));
      },
    )
    ..define(
      'audio chapter 1 is matched to text chapter 1, and text chapters 2 and 3 tell the same',
      (ctx, args) async {
        ctx.state['listening.rig'] = await ListeningRig.create(
          repeatedChapter: true,
        );
        await _started(ctx);
      },
    )
    ..define('listening hears words of both', (ctx, args) async {
      final rig = await _rig(ctx);
      rig.narrator = (_, ms) => (chapter: 1, from: ms ~/ msPerWord);
      await rig.pauseAndWait(_noon);
      expect(rig.results.first, isA<ListeningFound>());
    })
    ..define('no other chapter is suggested', (ctx, args) async {
      final rig = await _rig(ctx);
      expect(rig.service.state.suggestion, isNull);
      expect(await rig.heardCount(), 0);
    })
    ..define('no recognition runs', (ctx, args) async {
      expect((await _rig(ctx)).recogniser.requests, isEmpty);
    })
    ..define('the device is in low power mode', (ctx, args) async {
      (await _rig(ctx)).recogniser.loadNow = const DeviceLoad(lowPower: true);
    })
    ..define('the device reports that it is hot', (ctx, args) async {
      (await _rig(ctx)).recogniser.loadNow = const DeviceLoad(hot: true);
    })
    ..define('the listener pauses with the Text tab showing', (
      ctx,
      args,
    ) async {
      await (await _started(ctx)).pauseAndWait(_noon);
    })
    ..define('no recognition runs and the place counts as sure', (
      ctx,
      args,
    ) async {
      final rig = await _rig(ctx);
      expect(rig.recogniser.requests, isEmpty);
      expect(_isSure(rig, changed: false), isTrue);
    })
    ..define('a recognition has no result after 10 seconds', (ctx, args) async {
      await _recognitionRuns(ctx);
      final rig = await _rig(ctx);
      rig.clock.advance(const Duration(milliseconds: 9999));
      expect(rig.recogniser.isRunning, isTrue);
      // The service only listens to playback: it has no way to hold it up,
      // and what the controls do meanwhile reaches it at once.
      rig.service.playbackChanged(null);
      expect(rig.recogniser.isRunning, isFalse);
      ctx.state
        ..remove('listening.rig')
        ..remove('listening.started');
      await _recognitionRuns(ctx);
      (await _rig(ctx)).clock.advance(const Duration(seconds: 10));
    })
    ..define(
      'it is cancelled, nothing changes and the controls worked all the time',
      (ctx, args) async {
        final rig = await _rig(ctx);
        expect(rig.attempts.attempts.single.problem, ListeningProblem.tooSlow);
        await _expectCancelled(rig, tooSlow: true);
      },
    )
    // Results.
    ..define('the estimate is 40 paragraphs behind the narrator', (
      ctx,
      args,
    ) async {
      final rig = await _started(ctx);
      rig.narrator = (chapter, ms) =>
          (chapter: chapter, from: ms ~/ msPerWord + 40 * paragraphWords);
      expect(await rig.paragraphAt(0, _noon.inMilliseconds), 119);
    })
    ..define(
      'the listener pauses and the words are found once in the matched chapter',
      (ctx, args) async => (await _rig(ctx)).pauseAndWait(_noon),
    )
    ..define(
      'the estimated place moves to the paragraph being read and later positions follow from there',
      (ctx, args) async {
        final rig = await _rig(ctx);
        expect(await rig.paragraphAt(0, _noon.inMilliseconds), 159);
        final later = (await rig.paragraphAt(
          0,
          const Duration(minutes: 14).inMilliseconds,
        ))!;
        expect(later, inInclusiveRange(165, 180));
      },
    )
    ..define('the recognised words stand in two places of the text', (
      ctx,
      args,
    ) async {
      final rig = ctx.state['listening.rig'] = await ListeningRig.create(
        // The words of chapter 2 stand in chapter 3 again.
        repeatedChapter: true,
      );
      ctx.state['listening.started'] = true;
      await rig.start();
      rig
        ..narrator = ((_, ms) => (chapter: 1, from: ms ~/ msPerWord))
        ..play(_noon);
      ctx.state['listening.before'] = await rig.paragraphAt(0, 720000);
    })
    ..define(
      'the window holds only music, silence or words that are not in the text',
      (ctx, args) async {
        final rig = await _started(ctx);
        ctx.state['listening.before'] = await rig.paragraphAt(0, 720000);
        // Music and silence give no word at all.
        rig.saysInstead = [];
        await rig.pauseAndWait(const Duration(minutes: 11));
        expect(rig.service.state.status, isA<ListeningNotSure>());
        expect(await rig.heardCount(), 0);
        rig.saysInstead =
            'section 15 of the beacon 2nd reader this librivox recording is in '
                    'the public domain recording by a volunteer'
                .split(' ');
      },
    )
    ..define('the search ends', (ctx, args) async {
      await (await _rig(ctx)).pauseAndWait(_noon);
    })
    ..define('the result is not sure and the estimate does not change', (
      ctx,
      args,
    ) async {
      final rig = await _rig(ctx);
      expect(rig.results.last, isA<ListeningUnsure>());
      await _expectUnchanged(ctx, rig);
    })
    ..define('the estimate does not change', (ctx, args) async {
      await _expectUnchanged(ctx, await _rig(ctx));
    });
}

Future<void> _expectUnchanged(ScenarioContext ctx, ListeningRig rig) async {
  expect(rig.service.state.status, isA<ListeningNotSure>());
  expect(rig.service.state.suggestion, isNull);
  expect(await rig.heardCount(), 0);
  expect(await rig.paragraphAt(0, 720000), ctx.state['listening.before']);
}

bool _isSure(ListeningRig rig, {required bool changed}) =>
    switch (rig.service.state.status) {
      final ListeningPlaceSure sure => sure.pressed && sure.changed == changed,
      _ => false,
    };

Future<void> _expectCancelled(ListeningRig rig, {bool tooSlow = false}) async {
  expect(rig.recogniser.cancelled, 1);
  expect(rig.service.isListening, isFalse);
  await _lateAnswer(rig);
  expect(await rig.heardCount(), 0);
  expect(
    rig.service.state.status,
    tooSlow ? isA<ListeningNotAvailable>() : isNot(isA<ListeningPlaceSure>()),
  );
  expect(rig.service.state.suggestion, isNull);
  expect(rig.clock.pendingTimers, 0);
}
