/// Steps of `features/book-summaries/summaries-of-what-was-heard.feature` and
/// `summaries-ahead-of-time.feature` and `models-with-a-large-context.feature`.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/ahead_rig.dart';
import '../support/summary_rig.dart';
import 'registry.dart';

final class _World {
  _World(this.rig);

  final SummaryRig rig;
  late final ahead = AheadRig(rig);
  SummaryOutcome? outcome;

  static Future<_World> of(ScenarioContext ctx) async {
    if (ctx.state['summaries.world'] case final _World world) return world;
    final world = _World(await SummaryRig.create());
    addTearDown(world.rig.dispose);
    ctx.state['summaries.world'] = world;
    return world;
  }

  /// Without the requests for names, which have a feature of their own.
  List<AskedOf> get asked => [
    for (final a in rig.model!.asked)
      if (a.instruction != NameInstructions.chapter) a,
  ];
}

/// Registers the steps of the summaries of what was heard.
void registerSummariesSteps(StepRegistry registry) {
  registry
    ..define('the user has heard up to the middle of chapter 6', (
      ctx,
      args,
    ) async {
      (await _World.of(ctx)).rig.playChapters(5.5);
    })
    ..define('the user asks for the story so far', (ctx, args) async {
      final world = await _World.of(ctx);
      world.outcome = await world.rig.get(const SummarySubject.storySoFar());
    })
    ..define('no text after that place is sent', (ctx, args) async {
      final world = await _World.of(ctx);
      expect(world.outcome, isA<SummaryReady>());
      final places = [
        for (final m in RegExp(
          r'c(\d+)p(\d+)',
        ).allMatches(world.rig.model!.sent))
          (int.parse(m[1]!), int.parse(m[2]!)),
      ];
      // All of chapters 1 to 5; of the 20 paragraphs of chapter 6 only some
      // of the first half.
      for (var c = 1; c <= 5; c++) {
        expect(places, contains((c, 20)));
      }
      expect(places, contains((6, 1)));
      for (final (chapter, paragraph) in places) {
        expect(chapter < 6 || chapter == 6 && paragraph <= 10, isTrue);
      }
    })
    ..define(
      'the user asks about a character whose name does not occur in the text '
      'heard so far',
      (ctx, args) async {
        final world = await _World.of(ctx);
        world.rig
          ..chapters[6][3] = 'Only now Lucy appears.'
          ..playChapters(5.5);
        world.outcome = await world.rig.get(SummarySubject.character('Lucy'));
      },
    )
    ..define('the user is told so and no request is sent', (ctx, args) async {
      final world = await _World.of(ctx);
      expect(world.outcome, isA<SummaryNameNotHeard>());
      expect(world.asked, isEmpty);
    })
    ..define('the user chose 1,000,000 tokens and a chapter fits', (
      ctx,
      args,
    ) async {
      final world = await _World.of(ctx);
      world.rig
        ..model!.contextTokens = 1000000
        ..chapters = [
          // About 900,000 tokens as Golpo counts them.
          [for (var p = 1; p <= 900; p++) markedParagraph(1, p, words: 500)],
        ]
        ..chapterMs = 900 * 500 * 400
        ..playChapters(1);
      world.outcome = await world.rig.get(SummarySubject.chapter(0));
    })
    ..define('the chapter is sent in one request and is not cut into parts', (
      ctx,
      args,
    ) async {
      final world = await _World.of(ctx);
      expect(world.outcome, isA<SummaryReady>());
      expect(world.asked.single.text, world.rig.chapters.single.join('\n\n'));
    })
    ..define('a chapter that does not fit the context size', (ctx, args) async {
      final world = await _World.of(ctx);
      world.rig
        ..chapters = [
          [for (var p = 1; p <= 90; p++) markedParagraph(1, p)],
        ]
        ..playChapters(1);
    })
    ..define('the chapter is summarised', (ctx, args) async {
      final world = await _World.of(ctx);
      world.outcome = await world.rig.get(SummarySubject.chapter(0));
    })
    ..define(
      'it is summarised in parts and the summary covers the whole chapter',
      (ctx, args) async {
        final world = await _World.of(ctx);
        final parts = world.asked.take(world.asked.length - 1).toList();
        expect(parts.length, greaterThan(1));
        final sent = parts.map((a) => a.text).join('\n\n');
        expect(sent, world.rig.chapters.single.join('\n\n'));
        for (var i = 1; i <= parts.length; i++) {
          expect(world.asked.last.text, contains('Part $i: Summary $i.'));
        }
        final summary = (world.outcome! as SummaryReady).summary;
        expect(summary.text, 'Summary ${world.asked.length}.');
        expect(summary.reaches.blockEnd, 90);
      },
    )
    ..define('the server reports that it read far less than was sent', (
      ctx,
      args,
    ) async {
      final world = await _World.of(ctx);
      world.rig.playChapters(1);
      world.rig.model!.readTokens = (_) => 200;
      world.outcome = await world.rig.get(SummarySubject.chapter(0));
    })
    ..define(
      'no summary is shown and the user is told to raise the context size of '
      'the server',
      (ctx, args) async {
        final world = await _World.of(ctx);
        // The words for it are the screen's (SUM-305).
        expect(world.outcome, isA<SummaryTextCutOff>());
        expect(await world.rig.store.all(world.rig.bookId), isEmpty);
      },
    )
    ..define('a stored summary of a chapter', (ctx, args) async {
      final world = await _World.of(ctx);
      world.rig.playChapters(1.5);
      await world.rig.get(SummarySubject.chapter(1));
      expect(world.asked, hasLength(1));
    })
    ..define(
      'the user asks for the same summary again and has not listened further',
      (ctx, args) async {
        final world = await _World.of(ctx);
        world.outcome = await world.rig.get(SummarySubject.chapter(1));
      },
    )
    ..define('the stored one is shown without a request', (ctx, args) async {
      final world = await _World.of(ctx);
      expect((world.outcome! as SummaryReady).summary.text, 'Summary 1.');
      expect(world.asked, hasLength(1));
    })
    ..define(
      'the switch is on and chapters 1 to 5 were summarised while charging',
      (ctx, args) async {
        final world = await _World.of(ctx);
        await world.ahead.listen(5);
        await world.ahead.ahead.switchOn();
        expect(await world.ahead.stored, [0, 1, 2, 3, 4]);
        expect(world.asked, hasLength(5));
      },
    )
    ..define(
      'the story so far up to chapter 5 is made from the stored summaries',
      (ctx, args) async {
        final world = await _World.of(ctx);
        final summary = (world.outcome! as SummaryReady).summary;
        expect(summary.reaches.textChapter, 4);
        // One request more, with the summaries and no text of the book.
        expect(world.asked, hasLength(6));
        expect(world.asked.last.text, isNot(contains(RegExp(r'c\d+p\d+'))));
        for (var c = 1; c <= 5; c++) {
          expect(world.asked.last.text, contains('Chapter $c: Summary $c.'));
        }
      },
    )
    ..define('the device is not charging', (ctx, args) async {
      final world = await _World.of(ctx);
      world.ahead.mayWork = false;
      await world.ahead.listen(3);
      await world.ahead.ahead.switchOn();
    })
    ..define('no summary is made ahead of time', (ctx, args) async {
      final world = await _World.of(ctx);
      expect(world.asked, isEmpty);
      expect(await world.ahead.stored, isEmpty);
      // It was only the charger that was missing.
      world.ahead.mayWork = true;
      await world.ahead.ahead.look();
      expect(await world.ahead.stored, [0, 1, 2]);
    });
}
