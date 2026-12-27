/// Steps of "A correction moves the later chapters" (add-companion-texts
/// task 3.28): a real [ChapterMatcher] over an in-memory database.
library;

import 'package:drift/drift.dart' show Value;
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart' show addTearDown, expect, hasLength, isTrue;

import '../support/companion_link_world.dart';
import '../support/correction_points_support.dart';
import 'registry.dart';

const _key = 'matching.shift';
const _book = 'book-shift';

final class _ShiftWorld {
  _ShiftWorld(this.world);

  final CompanionLinkWorld world;
  final audio = CorrectionAudio();
  final texts = CorrectionTexts();
  late final matcher = ChapterMatcher(
    database: world.db,
    audio: AudioChapterSource(audio),
    texts: texts,
  );
  late List<MatchRow> before;
  late MatchEdit edit;

  static _ShiftWorld of(ScenarioContext ctx) => ctx.state[_key]! as _ShiftWorld;

  static Future<_ShiftWorld> start(
    ScenarioContext ctx,
    List<String> audio,
    List<String> text,
  ) async {
    final world = CompanionLinkWorld.create();
    addTearDown(world.dispose);
    final w = _ShiftWorld(world);
    w.audio.titles = audio;
    w.texts.titles = text;
    await world.addBook('Shift');
    await world.db
        .into(world.db.companionTexts)
        .insert(
          CompanionTextsCompanion.insert(
            id: 'shift-text',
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
    await w.matcher.ensure(_book);
    ctx.state[_key] = w;
    return w;
  }

  /// Matches the audio chapter titled [audioTitle] to the text chapter titled
  /// [textTitle], remembering the rows before.
  Future<void> correct(String audioTitle, String textTitle) async {
    before = (await matcher.snapshot(_book))!.rows;
    edit = await matcher.setTextChapter(
      _book,
      audio.titles.indexOf(audioTitle),
      texts.titles.indexOf(textTitle),
    );
  }

  String? textOf(String audioTitle) {
    final t = edit.snapshot.rows[audio.titles.indexOf(audioTitle)].text;
    return t == null ? null : texts.titles[t];
  }

  Future<List<TextCorrectionPoint>> points(int chapter) =>
      CorrectionPointStore(world.db).pointsFor(_book, chapter);
}

List<String> _n(int from, int to) => [
  for (var i = from; i <= to; i++) 'Chapter $i',
];

final _halfText = [..._n(1, 5), 'Chapter 5.5', ..._n(6, 8)];

/// Registers the steps.
void registerChapterMatchingShiftSteps(StepRegistry registry) {
  registry
    ..define(
      'an audiobook with chapters 1 to 9 and a text with chapters 1 to 5, a chapter 5.5 and chapters 6 to 8',
      (ctx, args) => _ShiftWorld.start(ctx, _n(1, 9), _halfText),
    )
    ..define(
      'the user matches audio {string} to text {string}',
      (ctx, args) =>
          _ShiftWorld.of(ctx).correct(args[0]! as String, args[1]! as String),
    )
    ..define(
      'the audio chapters 7, 8 and 9 are matched to the text chapters 6, 7 and 8',
      (ctx, args) {
        final w = _ShiftWorld.of(ctx);
        for (final n in [7, 8, 9]) {
          expect(w.textOf('Chapter $n'), 'Chapter ${n - 1}');
        }
      },
    )
    ..define(
      'an audiobook and a text that both have a chapter named {string} after a half chapter',
      (ctx, args) async {
        final name = args[0]! as String;
        await _ShiftWorld.start(
          ctx,
          [..._n(1, 7), name, 'Chapter 9'],
          [..._n(1, 5), 'Chapter 5.5', 'Chapter 6', name, 'Chapter 8'],
        );
      },
    )
    ..define(
      'the user matches the audio chapter that is really the half chapter',
      (ctx, args) => _ShiftWorld.of(ctx).correct('Chapter 6', 'Chapter 5.5'),
    )
    ..define(
      '{string} keeps its text chapter and the chapters around it move',
      (ctx, args) {
        final w = _ShiftWorld.of(ctx);
        final name = args[0]! as String;
        expect(w.textOf(name), name);
        expect(w.textOf('Chapter 7'), 'Chapter 6');
        expect(w.textOf('Chapter 9'), 'Chapter 8');
      },
    )
    ..define('the user corrected audio chapter {int} by hand', (
      ctx,
      args,
    ) async {
      final n = args[0]! as int;
      final w = await _ShiftWorld.start(ctx, _n(1, 12), _n(1, 14));
      await w.correct('Chapter $n', 'Chapter ${n + 1}');
    })
    ..define('the user corrects audio chapter {int}', (ctx, args) async {
      final n = args[0]! as int;
      await _ShiftWorld.of(ctx).correct('Chapter $n', 'Chapter ${n + 1}');
    })
    ..define('only audio chapters 5, 6 and 7 move', (ctx, args) {
      final w = _ShiftWorld.of(ctx);
      expect(w.edit.changedAudio, [3, 4, 5, 6]);
      expect(w.edit.movedLater, 3);
      for (final n in [5, 6, 7]) {
        expect(w.textOf('Chapter $n'), 'Chapter ${n + 1}');
      }
    })
    ..define('a correction moved the later chapters', (ctx, args) async {
      final w = await _ShiftWorld.start(ctx, _n(1, 9), _halfText);
      await w.correct('Chapter 6', 'Chapter 5.5');
      expect(w.edit.movedLater, 3);
    })
    ..define('the audiobook is matched again from the start', (
      ctx,
      args,
    ) async {
      final w = _ShiftWorld.of(ctx);
      // Without its details a stored match counts as stale.
      await w.world.db.customStatement('DELETE FROM settings');
      final result = await w.matcher.ensure(_book);
      expect(result.status == MatchStatus.rematched, isTrue);
    })
    ..define('every chapter has the same match as before', (ctx, args) async {
      final w = _ShiftWorld.of(ctx);
      expect((await w.matcher.snapshot(_book))!.rows, w.edit.snapshot.rows);
    })
    ..define('a later chapter has correction points', (ctx, args) async {
      final w = await _ShiftWorld.start(ctx, _n(1, 9), _halfText);
      final store = CorrectionPointStore(w.world.db);
      for (final (ms, word) in [(1000, 10), (2000, 20)]) {
        await store.add(
          bookId: _book,
          audioChapter: 6,
          audioMs: ms,
          word: word,
          chapter: correctionChapter,
          durationMs: 60000,
        );
      }
      ctx.state['matching.shift.points'] = await w.points(6);
    })
    ..define('a correction moves that chapter and the user undoes it', (
      ctx,
      args,
    ) async {
      final w = _ShiftWorld.of(ctx);
      await w.correct('Chapter 6', 'Chapter 5.5');
      expect(await w.points(6), hasLength(0));
      await w.matcher.undo(_book, w.edit.undo);
    })
    ..define('all matches and the correction points are as they were', (
      ctx,
      args,
    ) async {
      final w = _ShiftWorld.of(ctx);
      expect((await w.matcher.snapshot(_book))!.rows, w.before);
      expect(await w.points(6), ctx.state['matching.shift.points']);
      expect(await w.points(6), hasLength(2));
    });
}
