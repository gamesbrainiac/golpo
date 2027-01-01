// The people and places of what was heard: found, checked, joined, stored and
// shown (add-book-summaries D5, D6, D14 and D20).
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

  /// What the model finds in a text that has the key.
  late Map<String, String> finds;

  /// What it answers to the list of names.
  late String Function(String list) joins;

  setUp(() async {
    rig = await SummaryRig.create();
    rig.chapters[0][2] = 'Here Jonathan first came in, from Exeter.';
    rig.chapters[1][4] = 'They called Jonathan Mr. Harker in Bistritz.';
    rig.chapters[2][1] = 'Then Mr. Harker thought of Mina.';
    rig.chapters[2][18] = 'At last Lucy came in.';
    finds = {
      'Here Jonathan': 'PERSON | Jonathan | a solicitor\nPLACE | Exeter | home',
      'They called': 'PERSON | Mr. Harker | a guest\nPLACE | Bistritz | a town',
      'of Mina': 'PERSON | Mr. Harker | a traveller\nPERSON | Mina | a friend',
      'At last Lucy': 'PERSON | Lucy | a late guest',
    };
    joins = (_) => '1 | a solicitor on a journey';
    rig.model!.reply = (a) => switch (a.instruction) {
      NameInstructions.chapter => [
        for (final MapEntry(:key, :value) in finds.entries)
          if (a.text.contains(key)) value,
        if (!finds.keys.any(a.text.contains)) '-',
      ].join('\n'),
      NameInstructions.join => joins(a.text),
      _ => 'A summary.',
    };
  });
  tearDown(() => rig.dispose());

  RecordingModel model() => rig.model!;

  Future<SummaryOutcome?> find() => rig.service.findNames(rig.bookId).outcome;

  Future<BookNames> names() async =>
      ((await rig.service.recap(rig.bookId)) as RecapReady).names;

  /// "character Jonathan; Mr. Harker = a solicitor".
  Future<List<String>> shown() async => [
    for (final e in (await names()).entries)
      '${e.kind.name} ${e.names.join('; ')} = ${e.line}',
  ];

  List<AskedOf> askedWith(String instruction) => [
    for (final a in model().asked)
      if (a.instruction == instruction) a,
  ];

  Set<int> chaptersAsked() => {
    for (final a in askedWith(NameInstructions.chapter))
      int.parse(RegExp(r'c(\d+)p').firstMatch(a.text)![1]!),
  };

  group('a book heard up to chapter 3', () {
    setUp(() => rig.playChapters(3));

    test('each chapter is asked by itself, then the list; nothing is asked '
        'twice', () async {
      expect((await names()).missing, [0, 1, 2]);
      expect((await names()).entries, isEmpty);
      expect((await names()).reaches, isNull);

      joins = (list) {
        expect(
          list,
          '1 | PERSON | Jonathan | Chapter 1: a solicitor.\n'
          '2 | PLACE | Exeter | Chapter 1: home.\n'
          '3 | PERSON | Mr. Harker | Chapter 2: a guest. '
          'Chapter 3: a traveller.\n'
          '4 | PLACE | Bistritz | Chapter 2: a town.\n'
          '5 | PERSON | Mina | Chapter 3: a friend.\n'
          '6 | PERSON | Lucy | Chapter 3: a late guest.',
        );
        return '1 | a solicitor\n2 | his home\n3 | a traveller';
      };
      expect(await find(), isNull);

      final asked = model().asked;
      expect(asked, hasLength(4));
      for (var i = 0; i < 3; i++) {
        expect(asked[i].instruction, NameInstructions.chapter);
        expect(asked[i].text, rig.chapters[i].join('\n\n'));
      }
      final list = await names();
      expect(await shown(), [
        'character Mr. Harker = a traveller',
        'character Jonathan = a solicitor',
        'character Mina = a friend',
        'character Lucy = a late guest',
        'place Exeter = his home',
        'place Bistritz = a town',
      ]);
      expect((list.isComplete, list.model), (true, 'gemma'));
      expect(list.missing, isEmpty);
      expect(list.reaches!.textChapter, 2);
      expect(list.entries.first.textChapters, [1, 2]);

      rig.model = null;
      expect(await find(), isNull);
      expect(asked, hasLength(4));
    });

    test('joined by the model it is one, under all its names', () async {
      finds['They called'] = 'PERSON | Mr. Harker | Jonathan, as they call him';
      joins = (_) => '1, 3 | a solicitor on a journey';
      await find();
      final first = (await names()).entries.first;
      expect(first.names, ['Mr. Harker', 'Jonathan']);
      expect(first.line, 'a solicitor on a journey');
      expect(first.covers(SummarySubject.character('jonathan')), isTrue);
      expect(first.covers(SummarySubject.place('Jonathan')), isFalse);
      expect(first.covers(SummarySubject.character('Mina')), isFalse);
      expect(first.subject, SummarySubject.character('Mr. Harker'));
    });

    test('a name that the text does not have is not listed', () async {
      finds['Here Jonathan'] =
          'PERSON | Count Dracula | the vampire\n'
          'PERSON | Mina Harker; Jonathan | his wife to be\n'
          'PERSON | Lucy | comes later';
      rig.playChapters(1);
      await find();
      expect(await shown(), ['character Jonathan = his wife to be']);
    });

    test('tells how far it is', () async {
      final job = rig.service.findNames(rig.bookId);
      final seen = <(int, int, int?)>[];
      job.progressChanges.listen(
        (p) => seen.add((p.done, p.total, p.textChapter)),
      );
      await job.outcome;
      await pumpEventQueue();
      expect(seen, [(0, 4, 0), (1, 4, 1), (2, 4, 2), (3, 4, null)]);
    });

    test('chapters summarised before get names and no new summary', () async {
      await rig.get(_story);
      final before = model().asked.length;
      await find();
      for (final a in model().asked.skip(before)) {
        expect([
          NameInstructions.chapter,
          NameInstructions.join,
        ], contains(a.instruction));
      }
      expect(model().asked, hasLength(before + 4));
      expect(await rig.get(_story), isA<SummaryReady>());
      expect(model().asked, hasLength(before + 4));
    });
  });

  group('no spoilers', () {
    test('only the text heard is sent, and a chapter heard further is asked '
        'again', () async {
      rig.playChapters(2.5);
      await find();
      expect(model().sent, isNot(contains('Lucy')));
      expect(await shown(), isNot(contains(contains('Lucy'))));
      expect((await names()).isComplete, isTrue);

      // What was found stays in the list meanwhile.
      final before = await shown();
      rig.playChapters(3);
      expect(await shown(), before);
      final list = await names();
      expect(list.missing, [2]);
      expect((list.isComplete, list.isJoined), (false, true));
      expect(list.reaches!.blockEnd, lessThan(20));

      model().asked.clear();
      await find();
      expect(chaptersAsked(), {3});
      expect(model().asked, hasLength(2));
      expect(await shown(), contains('character Lucy = a late guest'));
      expect((await names()).isComplete, isTrue);
    });

    test('after "Reset progress" nothing from beyond is shown, no joined line '
        'either', () async {
      rig.playChapters(3);
      finds['They called'] = 'PERSON | Mr. Harker | Jonathan, as they call him';
      joins = (_) => '1, 3 | he who will think of Mina\n2 | left for good';
      await find();

      rig.playChapters(1);
      expect(await shown(), [
        'character Jonathan = a solicitor',
        'place Exeter = home',
      ]);
      expect((await names()).isJoined, isFalse);
      // In the middle of a chapter whose names come from all of it.
      rig.playChapters(2.5);
      final list = await shown();
      expect(list, isNot(contains(contains('Mina'))));
      expect((await names()).missing, [2]);

      // Heard again, it is there again without a request.
      final asked = model().asked.length;
      rig.playChapters(3);
      expect((await shown()).first, contains('= he who will think of Mina'));
      expect(await find(), isNull);
      expect(model().asked, hasLength(asked));
    });

    test('a list made after the reset replaces the one from before', () async {
      rig.playChapters(3);
      joins = (_) => '1 | knows Mina';
      await find();
      rig.playChapters(1);
      model().asked.clear();
      joins = (_) => '1 | new here';
      await find();
      expect(model().asked.single.instruction, NameInstructions.join);
      expect((await shown()).first, 'character Jonathan = new here');
    });

    test(
      'nothing heard, or the question of D16 open: nobody is asked',
      () async {
        expect(await find(), isA<SummaryNothingHeard>());
        rig
          ..playChapters(3)
          ..question = HeardBeforeQuestion(
            bookId: rig.bookId,
            upToMs: 9,
            chapter: null,
          );
        expect(await find(), isA<SummaryAsksHeardBefore>());
        expect(model().asked, isEmpty);
      },
    );

    test('what is heard while it runs is not in it', () async {
      rig.playChapters(1);
      final reply = model().reply!;
      model().reply = (a) {
        rig.playChapters(3);
        return reply(a);
      };
      await find();
      expect(chaptersAsked(), {1});
      expect((await names()).missing, [1, 2]);
      expect((await names()).reaches!.textChapter, 0);
    });
  });

  group('made anew when', () {
    setUp(() async {
      rig.playChapters(3);
      await find();
      model().asked.clear();
    });

    test('the text of a chapter is another', () async {
      rig.chapters[1][7] = 'Another paragraph.';
      expect(await shown(), isNot(contains(contains('Bistritz'))));
      expect((await names()).missing, [1]);
      await find();
      expect(chaptersAsked(), {2});
      expect(model().asked, hasLength(2));
    });

    test('the words of the last instruction are others', () async {
      await rig.world.db.customStatement(
        "UPDATE joined_names SET fingerprint = 'older'",
      );
      expect((await shown()).last, 'place Bistritz = a town');
      expect((await names()).isComplete, isFalse);
      await find();
      expect(model().asked.single.instruction, NameInstructions.join);
    });

    test('the words of the first instruction are others, or the row cannot be '
        'read', () async {
      for (final change in ["fingerprint = 'older'", "body = '[[{}]]'"]) {
        await rig.world.db.customStatement('DELETE FROM joined_names');
        await rig.world.db.customStatement('UPDATE chapter_names SET $change');
        expect(await shown(), isEmpty);
        expect((await names()).missing, [0, 1, 2]);
      }
      await rig.world.db.customStatement("UPDATE joined_names SET body = '7'");
      expect(await find(), isNull);
      expect(model().asked, hasLength(4));
    });
  });

  group('the names of a chapter are lost and nothing else', () {
    setUp(() => rig.playChapters(3));

    /// Fails as [failure] for the chapter with [key], until it is cleared.
    void lose(String key, String Function() failure) {
      final reply = model().reply!;
      model().reply = (a) =>
          a.instruction == NameInstructions.chapter && a.text.contains(key)
          ? failure()
          : reply(a);
    }

    test('by an answer that cannot be read', () async {
      await rig.get(_story);
      final reply = model().reply;
      lose('They called', () => 'The people are Jonathan and his host.');
      expect(
        (await find())! as SummaryServerFailed,
        isA<SummaryServerFailed>().having(
          (o) => o.failure,
          'failure',
          AiServerFailure.invalidAnswer,
        ),
      );
      expect(chaptersAsked(), {1, 2, 3});
      expect(
        await rig.store.read(rig.bookId, SummarySubject.chapter(1)),
        isNotNull,
      );
      expect(await shown(), isNot(contains(contains('Bistritz'))));
      expect(await shown(), contains('character Mina = a friend'));
      expect((await names()).missing, [1]);

      model()
        ..reply = reply
        ..asked.clear();
      expect(await find(), isNull);
      expect(chaptersAsked(), {2});
      expect(await shown(), contains('place Bistritz = a town'));
    });

    for (final failure in [
      AiServerFailure.timeout,
      AiServerFailure.answerCutOff,
      AiServerFailure.tooLarge,
      AiServerFailure.refused,
    ]) {
      test('by ${failure.name}', () async {
        lose('They called', () => throw AiServerException(failure));
        expect(((await find())! as SummaryServerFailed).failure, failure);
        expect((await names()).missing, [1]);
        expect((await names()).isJoined, isTrue);
      });
    }

    test('by a text that the server cut off', () async {
      model().readTokens = (a) => a.text.contains('They called') ? 100 : null;
      expect(await find(), isA<SummaryTextCutOff>());
      expect((await names()).missing, [1]);
    });

    test(
      'two in a row end it, and the next time the others go first',
      () async {
        rig.playChapters(5);
        model().reply = (_) =>
            throw const AiServerException(AiServerFailure.timeout);
        expect(await find(), isA<SummaryServerFailed>());
        expect(chaptersAsked(), {1, 2});
        model().asked.clear();
        expect(await find(), isA<SummaryServerFailed>());
        expect(chaptersAsked(), {3, 4});
      },
    );

    for (final failure in [
      AiServerFailure.cannotConnect,
      AiServerFailure.tokenRefused,
      AiServerFailure.limited,
    ]) {
      test('${failure.name} ends it at once', () async {
        model().reply = (_) => throw AiServerException(failure);
        expect(await find(), isA<SummaryServerFailed>());
        expect(model().asked, hasLength(1));
      });
    }

    test('the last request can fail too: the names stay, and it is made the '
        'next time', () async {
      joins = (_) => throw const AiServerException(AiServerFailure.timeout);
      expect(await find(), isA<SummaryServerFailed>());
      expect(await shown(), contains('character Jonathan = a solicitor'));
      expect((await names()).isComplete, isFalse);
      joins = (_) => 'Which list?';
      expect(await find(), isA<SummaryServerFailed>());
      model().asked.clear();
      joins = (_) => '1 | a solicitor abroad';
      expect(await find(), isNull);
      expect(model().asked, hasLength(1));
      expect(
        await shown(),
        contains('character Jonathan = a solicitor abroad'),
      );
    });
  });

  group('consent, stopping and turns', () {
    test('without a consent nothing is sent', () async {
      rig.playChapters(3);
      rig.model = null;
      expect(await find(), isA<SummaryNeedsConsent>());
    });

    test('a consent withdrawn between two chapters ends it', () async {
      rig.playChapters(3);
      final asked = model();
      final reply = asked.reply!;
      asked.reply = (a) {
        rig.model = null;
        return reply(a);
      };
      expect(await find(), isA<SummaryStopped>());
      expect(asked.asked, hasLength(1));
      expect((await names()).missing, [1, 2]);
    });

    test('another model between two chapters gets none of them', () async {
      rig.playChapters(3);
      final other = RecordingModel();
      final first = model();
      final reply = first.reply!;
      first.reply = (a) {
        rig.model = other;
        return reply(a);
      };
      expect(await find(), isA<SummaryStopped>());
      expect(first.asked, hasLength(1));
      expect(other.asked, isEmpty);
    });

    test('another model while a story goes first gets no names', () async {
      rig.playChapters(3);
      final other = RecordingModel();
      final first = model();
      final answer = Completer<String>();
      first.reply = (_) => answer.future;
      final story = rig.get(_story);
      final finding = find();
      while (first.asked.isEmpty) {
        await pumpEventQueue();
      }
      rig.model = other;
      answer.complete('One.');
      expect(await story, isA<SummaryStopped>());
      expect(await finding, isA<SummaryStopped>());
      expect(other.asked, isEmpty);
    });

    test('another model between two parts gets none of them', () async {
      rig.chapters = [
        [for (var p = 1; p <= 90; p++) markedParagraph(1, p)],
      ];
      rig.playChapters(1);
      final other = RecordingModel(name: 'qwen');
      model().reply = (_) {
        rig.model = other;
        return '-';
      };
      expect(await find(), isA<SummaryStopped>());
      expect(other.asked, isEmpty);
    });

    test('stopped: the chapters that were finished stay', () async {
      rig.playChapters(3);
      late NamesJob job;
      final reply = model().reply!;
      model().reply = (a) {
        if (model().asked.length == 2) job.stop();
        return reply(a);
      };
      job = rig.service.findNames(rig.bookId);
      expect(await job.outcome, isA<SummaryStopped>());
      expect(model().asked, hasLength(2));
      expect((await names()).missing, [1, 2]);
      expect(await shown(), hasLength(2));
    });

    for (final replaced in [false, true]) {
      test('a text that was ${replaced ? 'replaced' : 'removed'} takes its '
          'names with it', () async {
        rig.playChapters(3);
        await find();
        rig.playChapters(4);
        model().asked.clear();
        model().reply = (_) async {
          if (replaced) {
            await rig.replaceText();
          } else {
            await rig.world.service.unlink(
              rig.bookId,
              choice: UnlinkChoice.keepFile,
            );
          }
          return '-';
        };
        expect(await find(), isA<SummaryStopped>());
        expect(model().asked, hasLength(1));
        expect(await rig.store.chapterNames(rig.bookId), isEmpty);
        expect(await rig.store.joinedNames(rig.bookId), isNull);
      });
    }

    /// The first request with [instruction] never ends by itself.
    Future<void> hang([String instruction = NameInstructions.chapter]) {
      final started = Completer<void>();
      final reply = model().reply!;
      model().reply = (a) {
        if (started.isCompleted || a.instruction != instruction) {
          return reply(a);
        }
        started.complete();
        return Completer<String>().future;
      };
      return started.future;
    }

    test('a story stops the running request and goes first, with all its '
        'chapters; the names go on after it', () async {
      rig.playChapters(3);
      final started = hang();
      final job = rig.service.findNames(rig.bookId);
      await started;
      expect(await rig.get(_story), isA<SummaryReady>());
      // The one that was stopped, three chapters and the story.
      expect(
        [for (final a in model().asked.take(5)) a.instruction],
        [
          NameInstructions.chapter,
          for (var i = 0; i < 3; i++) SummaryInstructions.chapter,
          SummaryInstructions.storySoFar,
        ],
      );
      expect(await job.outcome, isNull);
      expect(model().asked, hasLength(9));
      expect((await names()).isComplete, isTrue);
    });

    test('so does one chapter for the request that joins them', () async {
      rig.playChapters(2);
      final started = hang(NameInstructions.join);
      final job = rig.service.findNames(rig.bookId);
      await started;
      expect(await rig.get(SummarySubject.chapter(0)), isA<SummaryReady>());
      expect(await job.outcome, isNull);
      expect(askedWith(NameInstructions.join), hasLength(2));
      expect(askedWith(NameInstructions.chapter), hasLength(2));
    });

    test('a stored summary stops nothing', () async {
      rig.playChapters(3);
      await rig.get(_story);
      final gate = Completer<String>();
      final started = Completer<void>();
      final reply = model().reply!;
      model().reply = (a) {
        if (started.isCompleted) return reply(a);
        started.complete();
        return gate.future;
      };
      final job = rig.service.findNames(rig.bookId);
      await started.future;
      expect(await rig.get(_story), isA<SummaryReady>());
      gate.complete('-');
      expect(await job.outcome, isNull);
      expect(askedWith(NameInstructions.chapter), hasLength(3));
    });

    test('to be stopped for a summary is no failed try', () async {
      rig.playChapters(3);
      final started = hang();
      final job = rig.service.findNames(rig.bookId);
      await started;
      final summary = rig.get(SummarySubject.chapter(0));
      await summary;
      job.stop();
      expect(await job.outcome, isA<SummaryStopped>());
      model().asked.clear();
      await find();
      // It would come last if it counted.
      expect(
        askedWith(NameInstructions.chapter).first.text,
        contains('Here Jonathan'),
      );
    });

    test('it can be stopped while it waits for a story', () async {
      rig.playChapters(3);
      final gate = Completer<String>();
      model().reply = (_) => gate.future;
      final story = rig.get(_story);
      final job = rig.service.findNames(rig.bookId);
      await pumpEventQueue();
      job.stop();
      expect(await job.outcome, isA<SummaryStopped>());
      gate.complete('A summary.');
      await story;
      expect(askedWith(NameInstructions.chapter), isEmpty);
    });

    test('two at once make everything once', () async {
      rig.playChapters(3);
      expect(await Future.wait([find(), find()]), [null, null]);
      expect(model().asked, hasLength(4));
    });

    test('an older job replaces nothing newer', () async {
      rig.playChapters(2.5);
      final gate = Completer<void>();
      final started = Completer<void>();
      final reply = model().reply!;
      model().reply = (a) async {
        if (!started.isCompleted) started.complete();
        await gate.future;
        return reply(a);
      };
      final old = rig.service.findNames(rig.bookId);
      await started.future;
      rig.playChapters(4);
      final further = find();
      await pumpEventQueue();
      gate.complete();
      expect(await old.outcome, isNull);
      expect(await further, isNull);
      expect((await names()).isComplete, isTrue);
      expect((await names()).reaches!.textChapter, 3);
    });

    test('a library that cannot store', () async {
      rig.playChapters(1);
      await rig.world.db.customStatement(
        'CREATE TRIGGER no BEFORE INSERT ON chapter_names '
        "BEGIN SELECT RAISE(ABORT, 'no'); END",
      );
      expect(await find(), isA<SummaryStorageFailed>());
    });
  });

  group('sizes', () {
    test(
      'a long chapter goes out in parts that fit, each checked by itself',
      () async {
        rig.chapters = [
          [
            for (var p = 1; p <= 90; p++)
              p == 1
                  ? 'Mina came first.'
                  : p == 90
                  ? 'Lucy Hill came last, and Lucy laughed.'
                  : markedParagraph(1, p),
          ],
        ];
        rig.playChapters(1);
        model().reply = (a) => a.instruction == NameInstructions.chapter
            ? 'PERSON | Mina | a guest\nPERSON | Lucy Hill; Lucy | another'
            : '1 | the first\n2 | the last';
        expect(await find(), isNull);
        final parts = askedWith(NameInstructions.chapter);
        expect(parts.length, greaterThan(1));
        expect(
          parts.map((a) => a.text).join('\n\n'),
          rig.chapters.single.join('\n\n'),
        );
        for (final a in model().asked) {
          expect(
            tokenCost(a.instruction) + tokenCost(a.text),
            lessThanOrEqualTo(4096 - 1000),
          );
        }
        expect(await shown(), [
          'character Mina = the first',
          'character Lucy Hill; Lucy = the last',
        ]);
        expect((await names()).entries.first.textChapters, [0]);
      },
    );

    test('a list that is too long goes without the oldest places, and they '
        'keep their lines', () async {
      rig.chapters = [
        for (var c = 1; c <= 20; c++)
          [
            for (var p = 1; p <= 6; p++)
              'So Anna$c and Bert$c went to Town$c. ${markedParagraph(c, p)}',
          ],
      ];
      rig.playChapters(20);
      model().reply = (a) {
        if (a.instruction == NameInstructions.join) return '1 | the first';
        final c = RegExp(r'Anna(\d+)').firstMatch(a.text)![1];
        const long = 'who has a long story that is told at length in here';
        return 'PERSON | Anna$c | a nurse $long\nPERSON | Bert$c | a smith $long'
            '\nPLACE | Town$c | a harbour $long';
      };
      expect(await find(), isNull);
      final list = model().asked.last;
      expect(list.instruction, NameInstructions.join);
      // The places heard of longest ago went first, and nobody else.
      expect(list.text, isNot(contains('Town1 ')));
      expect(list.text, contains('Town20 '));
      for (var c = 1; c <= 20; c++) {
        expect(list.text, allOf(contains('Anna$c '), contains('Bert$c ')));
      }
      expect(
        tokenCost(list.instruction) + tokenCost(list.text),
        lessThanOrEqualTo(4096 - 1000),
      );
      final all = (await names()).entries;
      expect(all, hasLength(60));
      expect(all.last.line, startsWith('a harbour who'));
      expect((await names()).isComplete, isTrue);
    });

    for (final each in [3, 4, 5]) {
      test('${40 * each} entries and the smallest context: as many are joined '
          'as fit', () async {
        rig.chapters = [
          for (var c = 1; c <= 40; c++)
            [
              [for (var i = 1; i <= each; i++) 'So Anna${c}x$i went.']
                  .join(' '),
              for (var p = 1; p <= 4; p++) markedParagraph(c, p),
            ],
        ];
        rig.playChapters(40);
        model().reply = (a) {
          if (a.instruction == NameInstructions.join) return '1 | the first';
          final c = RegExp(r'Anna(\d+)x').firstMatch(a.text)![1];
          return [
            for (var i = 1; i <= each; i++) 'PERSON | Anna${c}x$i | a nurse',
          ].join('\n');
        };
        expect(await find(), isNull);
        final list = model().asked.last;
        expect(list.instruction, NameInstructions.join);
        final count = list.text.split('\n').length;
        expect(count, greaterThan(20));
        expect(
          tokenCost(list.instruction) + tokenCost(list.text) + count * 20,
          lessThanOrEqualTo(4096),
        );
        expect((await names()).entries, hasLength(40 * each));
        expect((await names()).isComplete, isTrue);
      });
    }

    test('a context too small to work in', () async {
      rig.playChapters(1);
      model().contextTokens = 1500;
      expect(await find(), isA<SummaryTextCutOff>());
      expect(model().asked, isEmpty);
    });

    test('a very short chapter and a preface are not asked about', () async {
      rig
        ..titles = {0: 'Preface'}
        ..chapters[1] = ['Part Two begins here.']
        ..playChapters(3);
      expect((await names()).missing, [2]);
      await find();
      expect(chaptersAsked(), {3});
      expect((await names()).isComplete, isTrue);
    });

    test(
      'one entry alone needs no last request, and none needs none',
      () async {
        finds = {'Here Jonathan': 'PERSON | Jonathan | a solicitor'};
        rig.playChapters(1);
        expect(await find(), isNull);
        expect(model().asked, hasLength(1));
        expect((await names()).isComplete, isTrue);
        expect(await shown(), ['character Jonathan = a solicitor']);
      },
    );
  });

  group('the summary of a person', () {
    setUp(() {
      rig.playChapters(3);
      finds['They called'] = 'PERSON | Mr. Harker | Jonathan, as they call him';
      joins = (_) => '1, 3 | a solicitor on a journey';
    });

    test('is made from the passages with any of the names', () async {
      await find();
      model().asked.clear();
      final entry = (await names()).entries.first;
      expect(await rig.get(entry.subject), isA<SummaryReady>());
      final asked = model().asked.single;
      expect(
        asked.instruction,
        SummaryInstructions.character('Mr. Harker, also called Jonathan'),
      );
      expect(
        asked.text,
        endsWith(
          'PASSAGES\nHere Jonathan first came in, from Exeter.\n\n'
          'They called Jonathan Mr. Harker in Bistritz.\n\n'
          'Then Mr. Harker thought of Mina.',
        ),
      );
    });

    test('and from the chapter summaries with any of them', () async {
      await rig.get(_story);
      final reply = model().reply!;
      model().reply = (a) => a.instruction == SummaryInstructions.chapter
          ? 'Jonathan travels.'
          : reply(a);
      await rig.get(SummarySubject.chapter(0), again: true);
      await find();
      await rig.get(SummarySubject.character('Mr. Harker'));
      expect(model().asked.last.text, contains('Chapter 1: Jonathan travels.'));
    });

    test('a stored one stays when the names are found later', () async {
      final subject = SummarySubject.character('Jonathan');
      await rig.get(subject);
      await find();
      final asked = model().asked.length;
      expect(await rig.get(subject), isA<SummaryReady>());
      expect(model().asked, hasLength(asked));
      expect(
        ((await rig.service.recap(rig.bookId)) as RecapReady).summaryOf(
          subject,
        ),
        isNotNull,
      );
    });

    test('a place of the same name has nothing to do with it', () async {
      await find();
      await rig.get(SummarySubject.place('Jonathan'));
      expect(
        model().asked.last.instruction,
        SummaryInstructions.place('Jonathan'),
      );
    });
  });

  test('nothing that can be printed holds a name or a line', () async {
    rig.playChapters(3);
    final printed = <String>[];
    await runZoned(
      () async {
        final job = rig.service.findNames(rig.bookId);
        final outcome = await job.outcome;
        final list = await names();
        printed.add('$job $outcome $list ${list.entries} ${job.progress}');
      },
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => printed.add(line),
      ),
    );
    expect(printed, hasLength(1));
    for (final secret in ['Jonathan', 'solicitor', 'Exeter']) {
      expect(printed.single, isNot(contains(secret)));
    }
  });
}
