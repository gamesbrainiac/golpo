// The four summaries, made from what was heard (add-book-summaries D5 to D8,
// D14, D16 and D19).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/src/summaries/token_estimate.dart';
import 'package:test/test.dart';

import '../support/summary_rig.dart';

const _story = SummarySubject.storySoFar();

void main() {
  late SummaryRig rig;

  setUp(() async => rig = await SummaryRig.create());
  tearDown(() => rig.dispose());

  RecordingModel model() => rig.model!;

  Future<BookSummary> ready(
    SummarySubject subject, {
    bool again = false,
  }) async => ((await rig.get(subject, again: again)) as SummaryReady).summary;

  Future<List<int?>> storedChapters() async => [
    for (final s in await rig.store.all(rig.bookId))
      if (s.subject.kind == SummaryKind.chapter) s.subject.textChapter,
  ]..sort((a, b) => a!.compareTo(b!));

  /// Every marker ("c2p5") in [text].
  Set<String> places(String text) => {
    for (final m in RegExp(r'c\d+p\d+').allMatches(text)) m[0]!,
  };

  Set<String> chapter(int c) => {for (var p = 1; p <= 20; p++) 'c${c}p$p'};

  group('a chapter', () {
    test('goes out whole, with its instruction, and is stored', () async {
      rig.playChapters(2);
      final s = await ready(SummarySubject.chapter(1));
      expect(model().asked.single.instruction, SummaryInstructions.chapter);
      expect(places(model().sent), chapter(2));
      expect((s.text, s.model), ('Summary 1.', 'gemma'));
      expect(s.reaches.textChapter, 1);
      expect(await storedChapters(), [1]);
    });

    test('asked again it is the stored one, until more is heard', () async {
      rig.playChapters(1.5);
      final first = await ready(SummarySubject.chapter(1));
      expect((await ready(SummarySubject.chapter(1))).text, first.text);
      expect(model().asked, hasLength(1));
      rig.playChapters(1.8);
      final further = await ready(SummarySubject.chapter(1));
      expect(model().asked, hasLength(2));
      expect(further.reaches.blockEnd, greaterThan(first.reaches.blockEnd));
      await ready(SummarySubject.chapter(1), again: true);
      expect(model().asked, hasLength(3));
    });

    test('the stored one needs no consent', () async {
      rig.playChapters(1);
      await ready(SummarySubject.chapter(0));
      rig.model = null;
      expect(await rig.get(SummarySubject.chapter(0)), isA<SummaryReady>());
    });

    test('that was not heard', () async {
      rig.playChapters(1);
      expect(
        await rig.get(SummarySubject.chapter(4)),
        isA<SummaryNothingHeard>(),
      );
      expect(model().asked, isEmpty);
    });

    for (final (script, sentence, times) in [
      ('Latin', 'It was a dark and stormy night. ', 4),
      ('Russian', 'Незнакомец появился в начале февраля. ', 4),
      ('Chinese', '陌生人在二月初的一个冬日来到这里。', 2),
      ('Bengali', 'আগন্তুক ফেব্রুয়ারির শুরুতে এসেছিল। ', 4),
    ]) {
      test('$script, too long for the smallest context: all of it in parts '
          'that leave room for the answer', () async {
        rig.chapters = [
          [
            for (var p = 1; p <= 60; p++) 'c1p$p ${sentence * times}',
            // One paragraph alone is too long.
            'c1p61 ${sentence * (60 * times)}c1p62',
          ],
        ];
        rig.playedMs = summaryChapterMs;
        final outcome = await rig.get(SummarySubject.chapter(0));
        final asked = model().asked;
        expect(asked.length, greaterThan(2));
        final parts = asked.take(asked.length - 1).toList();
        for (final (i, a) in parts.indexed) {
          expect(
            a.instruction,
            SummaryInstructions.chapterPart(i + 1, parts.length),
          );
        }
        expect(places(parts.map((a) => a.text).join(' ')), {
          for (var p = 1; p <= 62; p++) 'c1p$p',
        });
        expect(asked.last.instruction, SummaryInstructions.joinParts);
        expect(asked.last.text, startsWith('Part 1: Summary 1.\n\nPart 2: '));
        for (final a in asked) {
          final read = tokenCost(a.instruction) + tokenCost(a.text);
          expect(read, lessThanOrEqualTo(4096 - 1000));
        }
        final last = 'Summary ${asked.length}.';
        expect((outcome as SummaryReady).summary.text, last);
      });
    }

    test('the parts of a model that never gets shorter end', () async {
      rig.chapters = [
        [for (var p = 1; p <= 90; p++) markedParagraph(1, p)],
      ];
      rig.playChapters(1);
      model().reply = (a) => a.text;
      final outcome = await rig.get(SummarySubject.chapter(0));
      expect(
        (outcome as SummaryServerFailed).failure,
        AiServerFailure.invalidAnswer,
      );
      expect(await storedChapters(), isEmpty);
    });

    test('a context too small to work in', () async {
      rig.playChapters(1);
      model().contextTokens = 1500;
      expect(
        await rig.get(SummarySubject.chapter(0)),
        isA<SummaryTextCutOff>(),
      );
      expect(model().asked, isEmpty);
    });
  });

  group('the story so far', () {
    test('makes the missing chapters first and sends nothing later than the '
        'place heard', () async {
      rig.playChapters(3.5);
      await ready(SummarySubject.chapter(1));
      final s = await ready(_story);
      expect(model().asked, hasLength(5));
      expect(places(model().sent), {
        ...chapter(1),
        ...chapter(2),
        ...chapter(3),
        for (var p = 1; p <= 8; p++) 'c4p$p',
      });
      expect(model().asked.last, (
        instruction: SummaryInstructions.storySoFar,
        text:
            'Chapter 1: Summary 2.\n\nChapter 2: Summary 1.\n\n'
            'Chapter 3: Summary 3.\n\nChapter 4: Summary 4.',
      ));
      expect(
        s.reaches,
        const SummaryPlace(audioChapter: 3, textChapter: 3, blockEnd: 8),
      );
      expect(await storedChapters(), [0, 1, 2, 3]);

      // One more chapter: the one that was only begun and the new one.
      rig.playChapters(5);
      await ready(_story);
      expect(model().asked, hasLength(8));
    });

    test('a stopped one keeps the chapters that were finished', () async {
      rig.playChapters(4);
      late SummaryJob job;
      model().reply = (a) {
        if (model().asked.length == 3) job.stop();
        return 'Finished.';
      };
      job = rig.service.summarise(rig.bookId, _story);
      expect(await job.outcome, isA<SummaryStopped>());
      expect(await storedChapters(), [0, 1]);
      expect(model().asked, hasLength(3));
      model().reply = null;
      await ready(_story);
      expect(model().asked, hasLength(6));
    });

    test('tells how far it is', () async {
      rig.playChapters(3);
      final job = rig.service.summarise(rig.bookId, _story);
      final seen = <(int, int, int?)>[];
      job.progressChanges.listen(
        (p) => seen.add((p.done, p.total, p.textChapter)),
      );
      await job.outcome;
      await pumpEventQueue();
      expect(seen, [(0, 4, 0), (1, 4, 1), (2, 4, 2), (3, 4, null)]);
      expect(job.progress!.fraction, 0.75);
    });

    test('joins the chapters in steps when they do not fit', () async {
      rig.chapters = [
        for (var c = 1; c <= 30; c++)
          [for (var p = 1; p <= 4; p++) markedParagraph(c, p)],
      ];
      rig.playChapters(30);
      final long = 'A sentence about it. ' * 30;
      model().reply = (a) =>
          a.instruction == SummaryInstructions.storySoFar ? 'Short.' : long;
      await ready(_story);
      final story = model().asked.skip(30).toList();
      expect(story.length, greaterThan(2));
      expect(story.first.text, startsWith('Chapter 1: A sentence'));
      expect(story.last.text, matches(RegExp(r'^Chapters 1 to \d+: Short\.')));
      expect(story.last.text, contains(' to 30: Short.'));
      for (final a in story) {
        expect(
          tokenCost(a.instruction) + tokenCost(a.text),
          lessThanOrEqualTo(4096 - 1000),
        );
      }
    });

    test('takes a very short chapter as it is, and no preface', () async {
      rig.titles = {0: 'Preface'};
      rig.chapters = [
        [for (var p = 1; p <= 20; p++) markedParagraph(1, p)],
        ['Part Two begins here.'],
        [for (var p = 1; p <= 20; p++) markedParagraph(3, p)],
      ];
      rig.playChapters(3);
      await ready(_story);
      expect(model().asked, hasLength(2));
      expect(
        model().asked.last.text,
        'Chapter 1: Part Two begins here.\n\nChapter 2: Summary 1.',
      );
    });

    test(
      'an outdated chapter summary that tells too much is not used',
      () async {
        rig.playChapters(2);
        model().reply = (_) => 'The butler did it.';
        await ready(SummarySubject.chapter(1));
        // "Reset progress", and begun again.
        rig.playChapters(1.5);
        model().reply = null;
        await ready(_story);
        expect(model().sent, isNot(contains('butler')));
        expect(
          await rig.get(SummarySubject.character('Butler')),
          isA<SummaryNameNotHeard>(),
        );
      },
    );
  });

  group('a person or a place', () {
    setUp(() {
      rig.chapters[0][2] = 'Here Mina first came in.';
      rig.chapters[1][4] = 'Then Mina’s letter arrived.';
      rig.chapters[5][4] = 'Later Mina dies.';
      rig.playChapters(3);
    });

    test('is made from the passages and the stored chapter summaries with the '
        'name', () async {
      model().reply = (_) => 'Mina meets the Count.';
      await ready(SummarySubject.chapter(2));
      model().reply = (_) => 'Nobody comes.';
      await ready(SummarySubject.chapter(1));
      model().asked.clear();
      final s = await ready(SummarySubject.character(' Mina '));
      expect(model().asked.single, (
        instruction: SummaryInstructions.character('Mina'),
        text:
            'SUMMARIES\nChapter 3: Mina meets the Count.\n\n'
            'PASSAGES\nHere Mina first came in.\n\n'
            'Then Mina’s letter arrived.',
      ));
      expect(s.reaches.textChapter, 2);
      await ready(SummarySubject.character('mina'));
      expect(model().asked, hasLength(1));
      await ready(SummarySubject.place('Mina'));
      expect(model().asked.last.instruction, SummaryInstructions.place('Mina'));
    });

    test('a name in a summary alone is enough', () async {
      model().reply = (_) => 'Holt tells his story.';
      await ready(SummarySubject.chapter(0));
      await ready(SummarySubject.character('Holt'));
      expect(model().asked.last.text, endsWith('PASSAGES\n'));
      expect(model().asked.last.text, contains('Holt tells his story.'));
    });

    test(
      'a name that was not heard: nobody is asked, also without consent',
      () async {
        for (final m in [rig.model, null]) {
          rig.model = m;
          for (final name in ['Lucy', '', '?!', 'x' * 20000]) {
            expect(
              await rig.get(SummarySubject.character(name)),
              isA<SummaryNameNotHeard>(),
            );
          }
        }
        rig.model = RecordingModel();
        rig.chapters[0][2] = 'Nobody.';
        rig.chapters[1][4] = 'Nobody.';
        expect(
          await rig.get(SummarySubject.character('Mina')),
          isA<SummaryNameNotHeard>(),
        );
        expect(model().asked, isEmpty);
      },
    );

    test('many passages: they fit, and half the room is theirs', () async {
      rig.chapters = [
        for (var c = 1; c <= 8; c++)
          [for (var p = 1; p <= 20; p++) 'Mina ${markedParagraph(c, p)}'],
      ];
      rig.playChapters(8);
      model().reply = (_) => 'Mina is here. ' * 60;
      await ready(_story);
      await ready(SummarySubject.character('Mina'));
      final a = model().asked.last;
      expect(
        tokenCost(a.instruction) + tokenCost(a.text),
        lessThanOrEqualTo(4096 - 1000),
      );
      final [summaries, passages] = a.text.split('PASSAGES\n');
      expect(places(passages), containsAll(['c1p1', 'c8p20']));
      expect(tokenCost(passages), greaterThan(tokenCost(summaries)));
      expect(summaries, contains('Chapter 1: Mina'));
      expect(summaries, contains('Chapter 8: Mina'));
    });
  });

  group('consent and stopping', () {
    test('without a model nothing is sent', () async {
      rig.playChapters(2);
      rig.model = null;
      for (final subject in [_story, SummarySubject.chapter(0)]) {
        expect(await rig.get(subject), isA<SummaryNeedsConsent>());
      }
    });

    test('a consent withdrawn between two parts ends it', () async {
      rig.chapters = [
        [for (var p = 1; p <= 90; p++) markedParagraph(1, p)],
      ];
      rig.playChapters(1);
      final asked = model();
      asked.reply = (_) {
        rig.model = null;
        return 'One.';
      };
      expect(
        await rig.get(SummarySubject.chapter(0)),
        isA<SummaryNeedsConsent>(),
      );
      expect(asked.asked, hasLength(1));
      expect(await storedChapters(), isEmpty);
    });

    test('another model between two parts gets none of them', () async {
      rig.chapters = [
        [for (var p = 1; p <= 90; p++) markedParagraph(1, p)],
      ];
      rig.playChapters(1);
      final other = RecordingModel(name: 'qwen');
      model().reply = (_) {
        rig.model = other;
        return 'One.';
      };
      expect(await rig.get(SummarySubject.chapter(0)), isA<SummaryStopped>());
      expect(other.asked, isEmpty);
    });

    test('stopped before it starts, or while the last answer comes', () async {
      rig.playChapters(1);
      final early = rig.service.summarise(rig.bookId, _story)..stop();
      expect(await early.outcome, isA<SummaryStopped>());
      expect(model().asked, isEmpty);

      late SummaryJob job;
      model().reply = (_) {
        job.stop();
        return 'Too late.';
      };
      job = rig.service.summarise(rig.bookId, SummarySubject.chapter(0));
      expect(await job.outcome, isA<SummaryStopped>());
      expect(await rig.store.all(rig.bookId), isEmpty);
    });

    test('the store writes nothing once it is stopped', () async {
      final cancel = CancelToken();
      rig.playChapters(1);
      final made = rig.store.obtain(
        rig.bookId,
        _story,
        SummaryBasis(
          textId: (await rig.heard())!.textId,
          reaches: const SummaryPlace(
            audioChapter: 0,
            textChapter: 0,
            blockEnd: 1,
          ),
          fingerprint: 'f',
        ),
        () async {
          // After the last check of whoever makes it.
          scheduleMicrotask(cancel.cancel);
          return const MadeSummary(text: 'T', model: 'm');
        },
        cancel: cancel,
      );
      await expectLater(made, throwsA(isA<AiServerException>()));
      expect(await rig.store.all(rig.bookId), isEmpty);
    });

    test('two that need the same chapter make it once, and a stopped one does '
        'not wait', () async {
      rig.playChapters(2);
      final gate = Completer<String>();
      final started = Completer<void>();
      model().reply = (_) {
        if (!started.isCompleted) started.complete();
        return gate.future;
      };
      final a = rig.service.summarise(rig.bookId, SummarySubject.chapter(0));
      await started.future;
      final b = rig.service.summarise(rig.bookId, _story);
      final c = rig.service.summarise(rig.bookId, SummarySubject.chapter(1));
      await pumpEventQueue();
      c.stop();
      expect(await c.outcome, isA<SummaryStopped>());
      expect(model().asked, hasLength(1));
      gate.complete('Done.');
      await a.outcome;
      expect(await b.outcome, isA<SummaryReady>());
      expect(model().asked, hasLength(3));
    });
  });

  test('what is heard while it runs is not in what is stored', () async {
    rig.playChapters(1.5);
    model().reply = (_) {
      rig.playChapters(8);
      return 'Then.';
    };
    final s = await ready(_story);
    expect(s.reaches.textChapter, 1);
    expect(places(model().sent), isNot(contains('c2p9')));
    final stored = await rig.store.read(rig.bookId, _story);
    expect(stored!.reaches, s.reaches);
  });

  group('answers', () {
    setUp(() => rig.playChapters(1));

    Future<SummaryOutcome> one() => rig.get(SummarySubject.chapter(0));

    test('a text that was cut off is not stored', () async {
      model().readTokens = (_) => 120;
      expect(await one(), isA<SummaryTextCutOff>());
      expect(await storedChapters(), isEmpty);
    });

    test('a server that reports enough, or nothing', () async {
      for (final read in [null, 0, 1400, 9000]) {
        model().readTokens = (_) => read;
        expect(
          await rig.get(SummarySubject.chapter(0), again: true),
          isA<SummaryReady>(),
          reason: '$read',
        );
      }
    });

    test('an empty answer', () async {
      model().reply = (_) => ' \n';
      expect(
        ((await one()) as SummaryServerFailed).failure,
        AiServerFailure.invalidAnswer,
      );
      expect(await storedChapters(), isEmpty);
    });

    test('each failure of the server', () async {
      for (final failure in AiServerFailure.values) {
        model().reply = (_) => throw AiServerException(failure, statusCode: 7);
        final outcome = await one();
        switch (failure) {
          case AiServerFailure.cancelled:
            expect(outcome, isA<SummaryStopped>());
          case AiServerFailure.noConsent:
            expect(outcome, isA<SummaryNeedsConsent>());
          default:
            outcome as SummaryServerFailed;
            expect((outcome.failure, outcome.statusCode), (failure, 7));
        }
      }
      expect(await storedChapters(), isEmpty);
    });

    test('a library that cannot store', () async {
      await rig.world.db.customStatement(
        'CREATE TRIGGER no BEFORE INSERT ON book_summaries '
        "BEGIN SELECT RAISE(ABORT, 'no'); END",
      );
      expect(await one(), isA<SummaryStorageFailed>());
    });
  });

  group('nothing to work with', () {
    Future<void> both(TypeMatcher<Object> matcher) async {
      expect(await rig.service.recap(rig.bookId), matcher);
      for (final subject in [
        _story,
        SummarySubject.chapter(0),
        SummarySubject.character('Mina'),
      ]) {
        expect(await rig.get(subject), matcher);
      }
      expect(model().asked, isEmpty);
    }

    test('no text', () async {
      rig.chapters = [];
      await both(isA<SummaryNeedsText>());
    });

    test('nothing heard yet', () => both(isA<SummaryNothingHeard>()));

    test('the question about before is open', () async {
      rig.question = HeardBeforeQuestion(
        bookId: rig.bookId,
        upToMs: 9,
        chapter: null,
      );
      await both(isA<SummaryAsksHeardBefore>());
    });

    test('a chapter that cannot be read', () async {
      rig
        ..playChapters(2)
        ..unreadable = 1;
      await both(isA<SummaryTextUnreadable>());
    });
  });

  test('the tab gets the chapters heard and the current summaries', () async {
    rig.playChapters(2.5);
    await ready(_story);
    await ready(SummarySubject.chapter(0));
    var state = (await rig.service.recap(rig.bookId)) as RecapReady;
    expect([for (final c in state.chapters) c.textChapter], [0, 1, 2]);
    expect(state.summaries, hasLength(4));
    expect(state.summaryOf(_story), isNotNull);

    rig.playChapters(1.5);
    state = (await rig.service.recap(rig.bookId)) as RecapReady;
    expect(
      [for (final s in state.summaries) s.subject],
      [SummarySubject.chapter(0)],
    );
    expect(state.summaryOf(_story), isNull);
  });

  group('a summary from before the listener went on', () {
    final mina = SummarySubject.character('Mina');

    setUp(() async {
      rig.chapters[0][2] = 'Here Mina first came in.';
      rig.playChapters(1.5);
      await ready(_story);
      await ready(mina);
    });

    Future<RecapReady> recap() async =>
        (await rig.service.recap(rig.bookId)) as RecapReady;

    test('is an earlier one', () async {
      expect((await recap()).earlier, isEmpty);
      final chapterTwo = SummarySubject.chapter(1);
      for (final (heard, earlier) in [
        // Further in the same chapter, to its end, and into another one.
        (1.8, {_story, mina, chapterTwo}),
        (2.0, {_story, mina, chapterTwo}),
        (3.5, {_story, mina, chapterTwo}),
      ]) {
        rig.playChapters(heard);
        final state = await recap();
        expect({for (final s in state.earlier) s.subject}, earlier);
        expect(state.summaryOf(SummarySubject.chapter(0)), isNotNull);
        expect(state.summaryOf(_story), isNull);
      }
    });

    test('goes into no new story', () async {
      rig.playChapters(1.8);
      final old = (await recap()).earlier
          .firstWhere((s) => s.subject == SummarySubject.chapter(1))
          .text;
      final before = model().asked.length;
      await ready(_story);
      final sent = model().asked.skip(before).map((a) => a.text).join('\n');
      expect(sent, isNot(contains(old)));
      expect(places(sent), isNotEmpty, reason: 'chapter 2 is made again');
    });

    test('is not told while the question of D16 is open', () async {
      rig
        ..playChapters(1.8)
        ..question = HeardBeforeQuestion(
          bookId: rig.bookId,
          upToMs: 500000,
          chapter: null,
        );
      expect(
        await rig.service.recap(rig.bookId),
        isA<SummaryAsksHeardBefore>(),
      );
    });

    test('is gone when less counts as heard', () async {
      rig.playChapters(1.3);
      expect((await recap()).earlier, isEmpty);
      rig.playChapters(1);
      expect((await recap()).earlier, isEmpty);
    });

    test('is gone when what it was made from has changed', () async {
      rig
        ..playChapters(2)
        ..chapters[0][5] = 'Another paragraph.';
      // Chapter 2 itself is the same.
      expect(
        [for (final s in (await recap()).earlier) s.subject],
        [SummarySubject.chapter(1)],
      );
    });
  });

  test('nothing that can be printed holds text, name or answer', () async {
    rig.chapters[0][2] = 'Here Mina first came in.';
    rig.playChapters(1);
    model().reply = (_) => 'The secret answer.';
    final printed = <String>[];
    await runZoned(
      () async {
        final job = rig.service.summarise(
          rig.bookId,
          SummarySubject.character('Mina'),
        );
        final outcome = await job.outcome as SummaryReady;
        printed.add('$job $outcome ${outcome.summary} ${job.progress}');
      },
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => printed.add(line),
      ),
    );
    expect(printed, hasLength(1));
    for (final secret in ['Mina', 'secret', 'c1p']) {
      expect(printed.single, isNot(contains(secret)));
    }
  });
}
