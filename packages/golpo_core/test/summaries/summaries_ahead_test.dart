// Summaries of finished chapters ahead of time (add-book-summaries D11, D14).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/ahead_rig.dart';
import '../support/summary_rig.dart';

void main() {
  late SummaryRig rig;
  late AheadRig device;

  setUp(() async {
    rig = await SummaryRig.create();
    device = AheadRig(rig);
  });
  tearDown(() => rig.dispose());

  SummariesAhead ahead() => device.ahead;

  /// The requests for summaries. Those for names have a group of their own.
  List<AskedOf> asked() => [
    for (final a in rig.model!.asked)
      if (a.instruction != NameInstructions.chapter) a,
  ];

  List<AskedOf> askedNames() => [
    for (final a in rig.model!.asked)
      if (a.instruction == NameInstructions.chapter) a,
  ];

  /// Every request waits until the returned one is completed.
  Completer<String> hold() {
    final answer = Completer<String>();
    rig.model!.reply = (_) => answer.future;
    return answer;
  }

  Future<void> until(bool Function() done) async {
    while (!done()) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
  }

  /// Chapter 1 needs several requests.
  void makeLong() => rig.chapters = [
    [for (var p = 1; p <= 90; p++) markedParagraph(1, p)],
    [for (var p = 1; p <= 20; p++) markedParagraph(2, p)],
  ];

  group('which chapters:', () {
    test('those heard to the end, and nothing twice', () async {
      await device.listen(2.5);
      await ahead().switchOn();
      expect(await device.stored, [0, 1]);
      expect(rig.model!.sent, isNot(contains('c3p')));
      expect(device.made, [rig.bookId, rig.bookId]);
      await ahead().look();
      await ahead().look(everywhere: true);
      expect(asked(), hasLength(2));
      await device.listen(3);
      await ahead().look();
      expect(await device.stored, [0, 1, 2]);
    });

    test('none while it is off, and none by itself before', () async {
      await device.listen(3);
      await ahead().look();
      expect(asked(), isEmpty);
      expect(device.checks, 0);
    });

    test('no preface, and no chapter of a few words', () async {
      rig
        ..titles = {0: 'Preface'}
        ..chapters[1] = ['Part one.'];
      await device.listen(4);
      await ahead().switchOn();
      expect(await device.stored, [2, 3]);
    });

    test('of no book that was not started or is finished', () async {
      rig.playChapters(3);
      await ahead().switchOn();
      expect(asked(), isEmpty);
      await device.listen(3, finished: true);
      await ahead().look();
      expect(asked(), isEmpty);
    });

    test('of no book that asks whether the part before was heard', () async {
      rig.question = HeardBeforeQuestion(
        bookId: rig.bookId,
        upToMs: 3 * summaryChapterMs,
        chapter: null,
      );
      await device.listen(3);
      await ahead().switchOn();
      expect(asked(), isEmpty);
      // Answered: nothing else has changed.
      rig.question = null;
      await ahead().look();
      expect(await device.stored, [0, 1, 2]);
    });

    test('the book played last comes first', () async {
      final db = rig.world.db;
      final other = await rig.world.addBook('Emma');
      await rig.world.db.customStatement(
        'INSERT INTO companion_texts '
        '(id, book_id, format, title, source_kind, size, sha256, '
        'converted_version, imported_at) '
        "VALUES ('other', ?, 'txt', 'Emma', 'device', 1, 'x', 1, 0)",
        [other],
      );
      await device.listen(1);
      await db
          .into(db.progress)
          .insertOnConflictUpdate(
            ProgressCompanion.insert(
              bookId: other,
              lastPlayedAt: Value(
                device.clock.now().add(const Duration(hours: 1)),
              ),
            ),
          );
      expect(
        [for (final b in await startedBooks(db)) b.id],
        [other, rig.bookId],
      );
    });
  });

  test('without a consent nothing is sent, and it is no failure', () async {
    final model = rig.model!;
    rig.model = null;
    await device.listen(2);
    await ahead().switchOn();
    expect(await device.stored, isEmpty);
    rig.model = model;
    await ahead().look();
    expect(await device.stored, [0, 1]);
  });

  group('it ends', () {
    test('between two chapters when the charger is pulled out', () async {
      await device.listen(3);
      rig.model!.reply = (_) {
        device.mayWork = false;
        return 'A summary.';
      };
      await ahead().switchOn();
      expect(await device.stored, [0]);
      expect(asked(), hasLength(1));
    });

    for (final (name, end) in [
      ('the charger is pulled out', () => device.mayWork = false),
      ('it is switched off', () => ahead().switchOff()),
    ]) {
      test('between two parts of a long chapter when $name', () async {
        makeLong();
        await device.listen(1);
        rig.model!.reply = (_) {
          end();
          return 'A summary.';
        };
        await ahead().switchOn();
        expect(asked(), hasLength(1));
        expect(await device.stored, isEmpty);
      });

      test('while the parts are joined when $name', () async {
        // Ten parts, whose answers are joined two by two.
        rig
          ..model = RecordingModel(contextTokens: 2048)
          ..chapters = [
            [for (var p = 1; p <= 110; p++) markedParagraph(1, p)],
          ];
        await device.listen(1);
        var joins = 0;
        rig.model!.reply = (request) {
          if (!request.text.startsWith('Part ')) {
            return List.filled(250, 'word').join(' ');
          }
          joins++;
          end();
          return 'A summary.';
        };
        await ahead().switchOn();
        expect(joins, 1);
        expect(await device.stored, isEmpty);
      });
    }

    test('after the running request when it is switched off', () async {
      await device.listen(3);
      final answer = hold();
      final work = ahead().switchOn();
      await until(() => asked().isNotEmpty);
      ahead().switchOff();
      answer.complete('The first chapter.');
      await work;
      expect(asked(), hasLength(1));
      // What was asked for already is kept.
      expect(await device.stored, [0]);
      await ahead().look();
      expect(asked(), hasLength(1));
    });

    test('before the next part when it is switched off', () async {
      makeLong();
      await device.listen(1);
      final answer = hold();
      final work = ahead().switchOn();
      await until(() => asked().isNotEmpty);
      ahead().switchOff();
      answer.complete('The first part.');
      await work;
      expect(asked(), hasLength(1));
      expect(await device.stored, isEmpty);
    });

    test('at once when the text is taken away or the app closes', () async {
      await device.listen(2);
      for (final end in [() => device.textGone!(), ahead().close]) {
        final answer = hold();
        final before = asked().length;
        final work = ahead().switchOn();
        await until(() => asked().length > before);
        end();
        answer.complete('Too late.');
        await work;
        expect(asked(), hasLength(before + 1));
        expect(await device.stored, isEmpty);
      }
    });
  });

  group('the user goes first:', () {
    test('nothing is begun while a summary is waited for', () async {
      await device.listen(2);
      device.isUserWaiting = true;
      await ahead().switchOn();
      expect(asked(), isEmpty);
      device.isUserWaiting = false;
      await ahead().look();
      expect(await device.stored, [0, 1]);
    });

    test('a request for something else ends the running one', () async {
      await device.listen(3);
      final answer = hold();
      final work = ahead().switchOn();
      await until(() => asked().isNotEmpty);
      device.isUserWaiting = true;
      ahead().makeWayFor(rig.bookId, SummarySubject.chapter(2));
      final wanted = rig.get(SummarySubject.chapter(2));
      answer.complete('The third chapter.');
      expect(await wanted, isA<SummaryReady>());
      await work;
      expect(await device.stored, [2]);
      // Being stopped is no failure: it goes on at once afterwards.
      device.isUserWaiting = false;
      await ahead().look();
      expect(await device.stored, [0, 1, 2]);
    });

    test('a request that needs the running chapter waits for it', () async {
      await device.listen(3);
      final answer = hold();
      final work = ahead().switchOn();
      await until(() => asked().isNotEmpty);
      device.isUserWaiting = true;
      ahead()
        ..makeWayFor(rig.bookId, SummarySubject.chapter(0))
        ..makeWayFor(rig.bookId, const SummarySubject.storySoFar());
      final story = rig.get(const SummarySubject.storySoFar());
      answer.complete('A summary.');
      expect(await story, isA<SummaryReady>());
      await work;
      // Three chapters and the story: none was made twice.
      expect(asked(), hasLength(4));
    });
  });

  group('a server that fails', () {
    void fail([AiServerFailure failure = AiServerFailure.cannotConnect]) =>
        rig.model!.reply = (_) => throw AiServerException(failure);

    Future<void> pass(Duration time) {
      device.clock.advance(time);
      return ahead().look();
    }

    test('is left alone for longer and longer', () async {
      rig.chapters = [
        for (var c = 1; c <= 30; c++)
          [for (var p = 1; p <= 4; p++) markedParagraph(c, p)],
      ];
      await device.listen(30);
      fail();
      await ahead().switchOn();
      expect(asked(), hasLength(1));
      // Whatever happens in the pause, nothing is sent.
      for (var i = 0; i < 20; i++) {
        await ahead().look(everywhere: true);
      }
      expect(asked(), hasLength(1));
      await pass(const Duration(minutes: 14));
      expect(asked(), hasLength(1));
      await pass(const Duration(minutes: 1));
      expect(asked(), hasLength(2));
      await pass(const Duration(minutes: 29));
      expect(asked(), hasLength(2));
      await pass(const Duration(minutes: 1));
      expect(asked(), hasLength(3));
      // A week, looked at every five minutes: four a day in the end.
      for (var i = 0; i < 7 * 24 * 12; i++) {
        await pass(const Duration(minutes: 5));
      }
      expect(asked().length, inInclusiveRange(25, 35));
    });

    test('is not blamed when the charger or the network went', () async {
      await device.listen(1);
      for (var i = 0; i < 5; i++) {
        rig.model!.reply = (_) {
          device.mayWork = false;
          throw const AiServerException(AiServerFailure.cannotConnect);
        };
        await (i == 0 ? ahead().switchOn() : ahead().look());
        expect(asked(), hasLength(i + 1));
        device.mayWork = true;
      }
      rig.model!.reply = null;
      await ahead().look();
      expect(await device.stored, [0]);
    });

    test('is asked again at once after it was changed', () async {
      await device.listen(2);
      fail();
      await ahead().switchOn();
      rig.model!.reply = null;
      await ahead().look();
      expect(await device.stored, isEmpty);
      await ahead().startAfresh();
      expect(await device.stored, [0, 1]);
    });

    test('with one chapter does not keep the others from it', () async {
      await device.listen(3);
      rig.model!.reply = (request) => request.text.contains('c1p1 ')
          ? throw const AiServerException(AiServerFailure.invalidAnswer)
          : 'A summary.';
      await ahead().switchOn();
      expect(await device.stored, isEmpty);
      for (var i = 0; i < 100; i++) {
        await pass(const Duration(hours: 6));
      }
      expect(await device.stored, [1, 2]);
      // And it is given up in the end.
      expect(asked(), hasLength(2 + SummariesAhead.mostTries));
    });
  });

  group('in the background', () {
    /// A week, looked at every five minutes as the app does.
    Future<void> week() async {
      for (var i = 0; i < 7 * 24 * 12; i++) {
        device.clock.advance(const Duration(minutes: 5));
        await ahead().look();
      }
    }

    int asksFor(int chapter) =>
        asked().where((a) => a.text.contains('c${chapter}p1 ')).length;

    for (final failure in [
      AiServerFailure.timeout,
      AiServerFailure.cannotConnect,
    ]) {
      test('a chapter that always fails (${failure.name}) does not keep the '
          'others from it', () async {
        await device.listen(4);
        rig.model!.reply = (request) => request.text.contains('c1p1 ')
            ? throw AiServerException(failure)
            : 'A summary.';
        ahead().leave();
        await ahead().switchOn();
        await week();
        expect(await device.stored, [1, 2, 3]);
        // The last try is kept for the return.
        expect(asksFor(1), SummariesAhead.mostTries - 1);
        expect(asked(), hasLength(3 + SummariesAhead.mostTries - 1));
        await ahead().comeBack();
        await week();
        expect(asksFor(1), SummariesAhead.mostTries);
        // And no return gives it another one.
        for (var i = 0; i < 5; i++) {
          ahead().leave();
          await week();
          await ahead().comeBack();
        }
        expect(asked(), hasLength(3 + SummariesAhead.mostTries));
      });
    }

    test('a server that is off the whole time leaves every chapter a try '
        'for the return', () async {
      await device.listen(4);
      rig.model!.reply = (_) =>
          throw const AiServerException(AiServerFailure.cannotConnect);
      ahead().leave();
      await ahead().switchOn();
      await week();
      expect(asked(), hasLength(4 * (SummariesAhead.mostTries - 1)));
      rig.model!.reply = null;
      // At once: the pause is over with the return.
      await ahead().comeBack();
      expect(await device.stored, [0, 1, 2, 3]);
      expect(asked(), hasLength(4 * SummariesAhead.mostTries));
    });

    for (final failsAway in [true, false]) {
      test('only the request that leaving cut off is given back, told '
          '${failsAway ? 'before' : 'after'} the return', () async {
        await device.listen(1);
        final cut = Completer<String>();
        rig.model!.reply = (_) => asked().length == 1
            ? cut.future
            : throw const AiServerException(AiServerFailure.timeout);
        final work = ahead().switchOn();
        await until(() => asked().isNotEmpty);
        ahead().leave();
        Future<void> lose() async {
          cut.completeError(const AiServerException(AiServerFailure.timeout));
          await work;
        }

        if (failsAway) await lose();
        await ahead().comeBack();
        if (!failsAway) await lose();
        await week();
        // The one that was cut off, and three that count.
        expect(asked(), hasLength(1 + SummariesAhead.mostTries));
      });
    }
  });

  test('a try that was kept is there when the return falls into the search for '
      'the next chapter', () async {
    await device.listen(1);
    rig.model!.reply = (_) =>
        throw const AiServerException(AiServerFailure.cannotConnect);
    ahead().leave();
    await ahead().switchOn();
    for (var i = 0; i < 20; i++) {
      device.clock.advance(SummariesAhead.longestPause);
      await ahead().look();
    }
    expect(asked(), hasLength(SummariesAhead.mostTries - 1));
    device.clock.advance(SummariesAhead.longestPause);
    rig.model!.reply = null;
    // The user comes back while the books are looked through.
    device.onBooks = () {
      device.onBooks = null;
      unawaited(ahead().comeBack());
    };
    await ahead().look();
    expect(await device.stored, [0]);
  });

  test('leaving and coming back again and again during one request gives one '
      'try back', () async {
    await device.listen(1);
    final last = Completer<String>();
    rig.model!.reply = (_) => asked().length == SummariesAhead.mostTries
        ? last.future
        : throw const AiServerException(AiServerFailure.invalidAnswer);
    await ahead().switchOn();
    device.clock.advance(SummariesAhead.longestPause);
    await ahead().look();
    device.clock.advance(SummariesAhead.longestPause);
    final work = ahead().look();
    await until(() => asked().length == SummariesAhead.mostTries);
    for (var i = 0; i < 5; i++) {
      ahead().leave();
      unawaited(ahead().comeBack());
    }
    last.completeError(const AiServerException(AiServerFailure.invalidAnswer));
    await work;
    for (var i = 0; i < 20; i++) {
      device.clock.advance(SummariesAhead.longestPause);
      await ahead().look();
    }
    expect(asked(), hasLength(1 + SummariesAhead.mostTries));
  });

  group('the names of finished chapters', () {
    setUp(() {
      rig.chapters[0][2] = 'Here Mina first came in.';
      rig.model!.reply = (a) => a.instruction == NameInstructions.chapter
          ? (a.text.contains('Mina') ? 'PERSON | Mina | a guest' : '-')
          : 'A summary.';
    });

    Future<BookNames> names() async =>
        ((await rig.service.recap(rig.bookId)) as RecapReady).names;

    Future<void> week() async {
      for (var i = 0; i < 7 * 24 * 12; i++) {
        device.clock.advance(const Duration(minutes: 5));
        await ahead().look();
      }
    }

    test('are found after the summaries, once, and not joined', () async {
      await device.listen(2.5);
      await ahead().switchOn();
      expect(
        [for (final a in rig.model!.asked) a.instruction],
        [
          SummaryInstructions.chapter,
          SummaryInstructions.chapter,
          NameInstructions.chapter,
          NameInstructions.chapter,
        ],
      );
      expect(rig.model!.sent, isNot(contains('c3p')));
      expect((await names()).entries.single.names, ['Mina']);
      expect((await names()).missing, [2]);
      await ahead().look(everywhere: true);
      expect(rig.model!.asked, hasLength(4));
    });

    test('are found for chapters that had a summary before', () async {
      await device.listen(2);
      await rig.get(const SummarySubject.storySoFar());
      final before = asked().length;
      await ahead().switchOn();
      expect(asked(), hasLength(before));
      expect(askedNames(), hasLength(2));
      expect(device.made, [rig.bookId, rig.bookId]);
    });

    for (final failure in [
      null,
      AiServerFailure.timeout,
      AiServerFailure.invalidAnswer,
    ]) {
      test('that always fail (${failure?.name ?? 'unreadable'}) keep no '
          'chapter from its summary and are given up', () async {
        await device.listen(2);
        rig.model!.reply = (a) => a.instruction != NameInstructions.chapter
            ? 'A summary.'
            : failure == null
            ? 'Which names?'
            : throw AiServerException(failure);
        await ahead().switchOn();
        expect(await device.stored, [0, 1]);
        expect(askedNames(), hasLength(1));
        // In the pause of the names the next chapter is summarised at once.
        await device.listen(3);
        await ahead().look();
        expect(await device.stored, [0, 1, 2]);
        expect(askedNames(), hasLength(1));
        await week();
        expect(askedNames(), hasLength(3 * SummariesAhead.mostTries));
        expect(asked(), hasLength(3));
      });
    }

    test('in the background keep their last try for the return', () async {
      await device.listen(1);
      final reply = rig.model!.reply!;
      rig.model!.reply = (a) => a.instruction == NameInstructions.chapter
          ? throw const AiServerException(AiServerFailure.cannotConnect)
          : reply(a);
      ahead().leave();
      await ahead().switchOn();
      await week();
      expect(askedNames(), hasLength(SummariesAhead.mostTries - 1));
      rig.model!.reply = reply;
      await ahead().comeBack();
      expect((await names()).entries, hasLength(1));
      expect(asked(), hasLength(1));
    });

    test('ask before every request whether it is allowed', () async {
      makeLong();
      await device.listen(1);
      await rig.get(SummarySubject.chapter(0));
      rig.model!.reply = (_) {
        device.mayWork = false;
        return '-';
      };
      await ahead().switchOn();
      expect(askedNames(), hasLength(1));
      expect(await rig.store.chapterNames(rig.bookId), isEmpty);
      // It was not the fault of the chapter.
      rig.model!.reply = (_) => '-';
      device.mayWork = true;
      await ahead().look();
      expect(await rig.store.chapterNames(rig.bookId), hasLength(1));
    });

    test('make way for the user, and end with the text', () async {
      await device.listen(1);
      await rig.get(SummarySubject.chapter(0));
      final ends = <void Function()>[
        () => ahead().makeWayFor(rig.bookId, const SummarySubject.storySoFar()),
        () => device.textGone!(),
        ahead().close,
      ];
      for (final end in ends) {
        final answer = hold();
        final before = askedNames().length;
        final work = ahead().switchOn();
        await until(() => askedNames().length > before);
        end();
        answer.complete('-');
        await work;
        expect(await rig.store.chapterNames(rig.bookId), isEmpty);
      }
    });
  });

  test(
    'a library that cannot be read is no error, and is tried later',
    () async {
      await device.listen(1);
      device.libraryError = StateError('locked');
      await ahead().switchOn();
      expect(device.looks, 1);
      await ahead().look();
      expect(device.looks, 1);
      device
        ..libraryError = null
        ..clock.advance(SummariesAhead.firstPause);
      await ahead().look();
      expect(await device.stored, [0]);
    },
  );
}
