/// Steps of "A shift the chapter lengths show is suggested"
/// (add-companion-texts task 3.31): a real [ChapterMatcher] over an in-memory
/// database, with the lengths and word counts of a real recording.
library;

import 'package:drift/drift.dart' show Value;
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart' show addTearDown, expect, isNotNull, isNull;

import '../support/companion_link_world.dart';
import '../support/length_shift_support.dart';
import 'registry.dart';

const _key = 'matching.length';
const _book = 'book-length';

final class _LengthWorld {
  _LengthWorld(this.world, ShiftCase book)
    : audio = ShiftAudio(book),
      text = ShiftText(book);

  final CompanionLinkWorld world;
  final ShiftAudio audio;
  final ShiftText text;
  late ChapterMatcher matcher = newMatcher();
  late List<MatchRow> before;
  ShiftSuggestion? suggestion;

  static _LengthWorld of(ScenarioContext ctx) =>
      ctx.state[_key]! as _LengthWorld;

  ChapterMatcher newMatcher() => ChapterMatcher(
    database: world.db,
    audio: AudioChapterSource(audio),
    texts: text,
    words: text,
  );

  static Future<_LengthWorld> start(ScenarioContext ctx, ShiftCase book) async {
    final world = CompanionLinkWorld.create();
    addTearDown(world.dispose);
    final w = _LengthWorld(world, book);
    await world.addBook('Length');
    await w.link('text-1');
    ctx.state[_key] = w;
    return w;
  }

  Future<void> link(String id) => world.db
      .into(world.db.companionTexts)
      .insert(
        CompanionTextsCompanion.insert(
          id: id,
          bookId: const Value(_book),
          format: 'epub',
          title: 'T',
          sourceKind: 'device',
          size: 1,
          sha256: 'x',
          convertedVersion: 1,
          importedAt: DateTime.utc(2026, 1, 1),
        ),
      );

  /// Matches the book and asks for a suggestion, as the card does.
  Future<void> compare() async {
    before = (await matcher.ensure(_book)).snapshot!.rows;
    suggestion = await matcher.shiftSuggestion(_book);
  }

  Future<void> expectUnmoved() async =>
      expect((await matcher.snapshot(_book))!.rows, before);
}

ShiftCase _half() => ShiftCase.half(secretGarden, 5);

/// Registers the steps.
void registerChapterMatchingLengthSteps(StepRegistry registry) {
  registry
    ..define(
      'an audiobook that counts on from a chapter 5.5 of its text',
      (ctx, args) => _LengthWorld.start(ctx, _half()),
    )
    ..define(
      'an audiobook that counts an interlude as its chapter 14',
      (ctx, args) => _LengthWorld.start(
        ctx,
        ShiftCase.interlude(secretGarden, 13, seconds: 291, words: 677),
      ),
    )
    ..define(
      'an audiobook with the right numbers and a text with an interlude that is not read aloud',
      (ctx, args) => _LengthWorld.start(
        ctx,
        ShiftCase.unread(secretGarden, 13, words: 677),
      ),
    )
    ..define(
      'shifted audiobooks with only 7 matched chapters, a range as a title, a match set by the user, a file of unknown length and a text without word counts',
      (ctx, args) async {
        final worlds = <_LengthWorld>[];
        for (final change in <void Function(ShiftCase)>[
          (b) => b.cutAudio(7),
          (b) => b.audioTitles[20] = 'Chapters 21-23',
          (b) {},
          (b) => b.seconds[9] = null,
          (b) {},
        ]) {
          final book = _half();
          change(book);
          worlds.add(await _LengthWorld.start(ctx, book));
        }
        await worlds[2].matcher.ensure(_book);
        await worlds[2].matcher.setTextChapter(_book, 0, 0);
        worlds[4].text.noWords = true;
        ctx.state['$_key.all'] = worlds;
      },
    )
    ..define('the lengths of each are compared', (ctx, args) async {
      for (final w in ctx.state['$_key.all']! as List<_LengthWorld>) {
        await w.compare();
      }
    })
    ..define('no correction is suggested for any of them', (ctx, args) async {
      for (final w in ctx.state['$_key.all']! as List<_LengthWorld>) {
        expect(w.suggestion, isNull);
        await w.expectUnmoved();
      }
    })
    ..define(
      'the lengths are compared',
      (ctx, args) => _LengthWorld.of(ctx).compare(),
    )
    ..define(
      'a correction from audio chapter {int} is suggested and no match has changed',
      (ctx, args) async {
        final w = _LengthWorld.of(ctx);
        final index = (args[0]! as int) - 1;
        expect(w.suggestion?.audio, index);
        expect(w.suggestion?.text, index);
        await w.expectUnmoved();
      },
    )
    ..define('no correction is suggested and no match has changed', (
      ctx,
      args,
    ) async {
      final w = _LengthWorld.of(ctx);
      expect(w.suggestion, isNull);
      await w.expectUnmoved();
    })
    ..define('the user accepts the suggested correction', (ctx, args) async {
      final w = _LengthWorld.of(ctx);
      await w.compare();
      final edit = await w.matcher.applyShift(_book, w.suggestion!);
      ctx.state['$_key.edit'] = edit;
    })
    ..define(
      'every later chapter has moved, and Undo gives the old matches back',
      (ctx, args) async {
        final w = _LengthWorld.of(ctx);
        final edit = ctx.state['$_key.edit']! as MatchEdit;
        expect(edit.snapshot.rows.map((r) => r.text), [
          for (var i = 0; i < edit.snapshot.rows.length; i++) i,
        ]);
        await w.matcher.undo(_book, edit.undo);
        await w.expectUnmoved();
      },
    )
    ..define('the user refuses the suggested correction', (ctx, args) async {
      final w = _LengthWorld.of(ctx);
      await w.compare();
      expect(w.suggestion, isNotNull);
      await w.matcher.dismissShift(_book);
    })
    ..define('it is not suggested again after the app restarts', (
      ctx,
      args,
    ) async {
      final w = _LengthWorld.of(ctx);
      w.matcher = w.newMatcher();
      await w.compare();
      expect(w.suggestion, isNull);
    })
    ..define('it is suggested again for a newly linked text', (
      ctx,
      args,
    ) async {
      final w = _LengthWorld.of(ctx);
      final db = w.world.db;
      await db.transaction(() async {
        await db.customStatement('DELETE FROM companion_texts');
        await db.dropBookDerivedData(_book);
        await w.link('text-2');
      });
      await w.compare();
      expect(w.suggestion, isNotNull);
    });
}
