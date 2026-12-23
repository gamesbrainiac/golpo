/// Step definitions for the estimated-position scenarios of the
/// `chapter-matching` domain features (task 3.15). Every step throws until the
/// task named by its scenario's `@wip` tag (TXT-316 to TXT-320) implements it;
/// TXT-326 turns the rest green. The fixture book those scenarios use is
/// described by `../fixtures/chapter_matching/estimate-book/manifest.json` and
/// loads through `../support/estimate_book_fixture.dart`.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/companion_backup_device.dart';
import '../support/companion_link_world.dart';
import '../support/correction_points_support.dart';
import '../support/estimate_book_fixture.dart';
import '../support/estimate_book_index.dart';
import '../support/word_index_support.dart';
import 'registry.dart';

/// The word-index scenarios' world (TXT-316): the real service over a
/// temporary storage root, with a converter that writes a real cache.
final class _IndexWorld {
  _IndexWorld(this.converter, this.world);

  final CachingTextConverter converter;
  final CompanionLinkWorld world;
  late CompanionLinked linked;
  Map<String, int?>? before;

  String get chapters => '${world.textsDirectory}/${linked.link.id}/chapters';
}

const _worldKey = 'estimate.indexWorld';

_IndexWorld _indexWorld(ScenarioContext ctx) {
  final existing = ctx.state[_worldKey] as _IndexWorld?;
  if (existing != null) return existing;
  final converter = CachingTextConverter(
    sampleWordDocument(),
    version: currentConverterVersion(TextFormat.epub),
  );
  final world = CompanionLinkWorld.create(realConverter: converter);
  addTearDown(world.dispose);
  return ctx.state[_worldKey] = _IndexWorld(converter, world);
}

Future<void> _link(_IndexWorld w) async {
  final book = await w.world.addBook('The Sample');
  final source = await w.world.pick(
    'book.epub',
    w.world.fixture('sample-book.epub'),
  );
  final outcome = await w.world.service.link(source, bookId: book).outcome;
  expect(outcome, isA<CompanionLinked>(), reason: '$outcome');
  w.linked = outcome as CompanionLinked;
}

Future<OpenedCompanionText> _open(_IndexWorld w) async {
  final opened = await w.world.newOpener().open(w.linked.link.id);
  expect(opened, isA<CompanionTextOpened>());
  return (opened as CompanionTextOpened).text;
}

/// The position-map scenarios' world (TXT-317): the fixture book's index, the
/// audio chapter under test and the estimate remembered between steps.
final class _MapWorld {
  _MapWorld(this.audioIndex) : manifest = loadEstimateBookManifest();

  final int audioIndex;
  final Map<String, Object?> manifest;
  late final WordIndex index = estimateBookIndex(manifest);

  late final ({int durationMs, String? textId}) chapterAudio =
      estimateBookAudio(manifest, audioIndex);

  late final ChapterWordIndex chapter = index.chapterById(
    chapterAudio.textId!,
  )!;

  late final PositionMap map = PositionMap.proportional(
    chapter: chapter,
    durationMs: chapterAudio.durationMs,
  );

  int? blockBefore;
  int? blockAfter;
  int? block;
  int? positionMs;
}

const _mapKey = 'estimate.mapWorld';

/// The audio chapters of the fixture book the scenarios use: chapter 1 begins
/// with 300 words of front matter, chapter 2 has 4,000 counted words,
/// chapter 4 has 100,000.
_MapWorld _mapWorld(ScenarioContext ctx, int audioIndex) {
  final existing = ctx.state[_mapKey] as _MapWorld?;
  if (existing != null) return existing;
  return ctx.state[_mapKey] = _MapWorld(audioIndex);
}

_MapWorld _current(ScenarioContext ctx) => ctx.state[_mapKey]! as _MapWorld;

/// Records any file, directory or link the code under test opens.
final class _RecordingIo extends IOOverrides {
  final List<String> touched = [];

  @override
  File createFile(String path) {
    touched.add(path);
    throw StateError('the estimate must not touch files: $path');
  }

  @override
  Directory createDirectory(String path) {
    touched.add(path);
    throw StateError('the estimate must not touch directories: $path');
  }

  @override
  Link createLink(String path) {
    touched.add(path);
    throw StateError('the estimate must not touch links: $path');
  }
}

/// Registers the estimate steps; each one fails until its task implements it.
void registerChapterMatchingEstimateSteps(StepRegistry registry) {
  registry
    ..define('a text is linked', (ctx, args) async {
      await _link(_indexWorld(ctx));
    })
    ..define(
      'the word-offset index exists before the Text tab first opens and no '
      'parsing happens on open',
      (ctx, args) async {
        final w = _indexWorld(ctx);
        expect(File('${w.chapters}/words.json').existsSync(), isTrue);
        final runs = w.converter.runs;
        final opened = await _open(w);
        expect(opened.rebuilt, isFalse);
        final index = await opened.wordIndex();
        expect(
          index,
          buildWordIndex(
            sampleWordDocument(
              version: currentConverterVersion(TextFormat.epub),
            ),
          ),
        );
        expect(w.converter.runs, runs, reason: 'nothing was converted');
      },
    )
    ..define('the converted cache is rebuilt from the stored file', (
      ctx,
      args,
    ) async {
      final w = _indexWorld(ctx);
      await _link(w);
      w.before = blockOfEveryWord((await (await _open(w)).wordIndex())!);
      Directory(w.chapters).deleteSync(recursive: true);
      final reopened = await _open(w);
      expect(reopened.rebuilt, isTrue);
    })
    ..define(
      'the index is rebuilt with it and the estimate gives the same results '
      'as before',
      (ctx, args) async {
        final w = _indexWorld(ctx);
        expect(File('${w.chapters}/words.json').existsSync(), isTrue);
        final after = blockOfEveryWord((await (await _open(w)).wordIndex())!);
        expect(w.before, isNotEmpty);
        expect(after, w.before);
      },
    );
  _defineMapSteps(registry);
  _defineCorrectionSteps(registry);
  _definePiecewiseSteps(registry);
  _defineScrollSteps(registry);
}

/// The steps of the position map (task 3.17).
void _defineMapSteps(StepRegistry registry) {
  registry
    ..define('a matched chapter of 4,000 counted words', (ctx, args) {
      final w = _mapWorld(ctx, 2);
      expect(w.chapter.totalWords, 4000);
    })
    ..define('the audio is exactly halfway through the chapter', (ctx, args) {
      final w = _current(ctx);
      w.positionMs = w.chapterAudio.durationMs ~/ 2;
      expect(w.positionMs! * 2, w.chapterAudio.durationMs);
      w.block = w.map.blockAt(w.positionMs!);
    })
    ..define('the estimate is the paragraph containing word 2,000', (
      ctx,
      args,
    ) {
      final w = _current(ctx);
      expect(w.map.wordAt(w.positionMs!), 2000);
      expect(w.block, w.chapter.blockOfWord(2000));
    })
    ..define('the audio is at 50 percent of the chapter at 1.0x', (ctx, args) {
      final w = _mapWorld(ctx, 2);
      w.positionMs = w.chapterAudio.durationMs ~/ 2;
      w.blockBefore = w.map.blockAt(w.positionMs!);
    })
    ..define('the speed is changed to 2.0x at the same position', (ctx, args) {
      // The map has no speed input: a media position is all it takes, and a
      // change of speed leaves the media position where it is.
      final w = _current(ctx);
      w.blockAfter = w.map.blockAt(w.positionMs!);
    })
    ..define('the estimated paragraph does not change', (ctx, args) {
      final w = _current(ctx);
      expect(w.blockAfter, isNotNull);
      expect(w.blockAfter, w.blockBefore);
    })
    ..define('a text chapter begins with 300 words of recognised front matter '
        'followed by 3,700 words of story', (ctx, args) {
      final w = _mapWorld(ctx, 1);
      expect(w.chapter.totalWords, 3700);
      // Two front matter blocks (120 + 180 words) count zero.
      expect(w.chapter.wordsInBlock(0), 0);
      expect(w.chapter.wordsInBlock(1), 0);
    })
    ..define('the audio is at 50 percent of its chapter', (ctx, args) {
      final w = _current(ctx);
      w.positionMs = w.chapterAudio.durationMs ~/ 2;
      w.block = w.map.blockAt(w.positionMs!);
    })
    ..define('the estimate is the paragraph containing story word 1,850', (
      ctx,
      args,
    ) {
      final w = _current(ctx);
      expect(w.map.wordAt(w.positionMs!), 1850);
      expect(w.block, w.chapter.blockOfWord(1850));
      // Counting the 300 front matter words would have given word 2,000 of
      // 4,000 raw words, which sits in another block.
      expect(w.block, 20);
    })
    ..define('a 100,000-word chapter plays with the Text tab open in the '
        'performance test', (ctx, args) {
      final w = _mapWorld(ctx, 4);
      expect(w.chapter.totalWords, 100000);
      final io = _RecordingIo();
      final watch = Stopwatch()..start();
      var calls = 0;
      IOOverrides.runWithIOOverrides(() {
        // Nine hours of 1 Hz position updates, as the Text tab samples
        // them, with the paragraph recomputed for each.
        final duration = w.chapterAudio.durationMs;
        for (var t = 0; t <= duration; t += 1000) {
          w.map.estimate(t);
          calls++;
        }
      }, io);
      watch.stop();
      ctx.state['estimate.perCallMs'] =
          watch.elapsedMicroseconds / 1000 / calls;
      ctx.state['estimate.touched'] = io.touched;
    })
    ..define(
      'each recomputation stays within 1 millisecond and audio output shows '
      'no underruns or position drift',
      (ctx, args) {
        // Domain part only: the underrun and drift check needs the engine and
        // is device-only (task 3.25). Here: the recomputation takes no engine
        // or file system, touched no file, and is cheap.
        final underGate = Platform.environment['GOLPO_GATE'] == '1';
        expect(ctx.state['estimate.touched'], isEmpty);
        expect(
          ctx.state['estimate.perCallMs']! as double,
          lessThan(budgetOf(underGate ? 5 : 1)),
        );
      },
    )
    ..define('the user seeks to the estimated time of a paragraph', (
      ctx,
      args,
    ) {
      final w = _mapWorld(ctx, 2);
      // Every paragraph of the chapter, a few in the middle named in turn.
      w.block = 19;
      w.positionMs = w.map.msOfBlock(19);
    })
    ..define('the estimate then returns the same paragraph', (ctx, args) {
      final w = _current(ctx);
      expect(w.map.blockAt(w.positionMs!), w.block);
      for (var b = 0; b < w.chapter.blockCount; b++) {
        expect(w.map.blockAt(w.map.msOfBlock(b)), b, reason: 'block $b');
      }
    });
}

// ---------------------------------------------------------------------------
// Correction points (task 3.18)
// ---------------------------------------------------------------------------

/// A chapter of 100 paragraphs of 10 words each: paragraph N is block N - 1,
/// whose first word is `10 * (N - 1) + 1`.
final _paragraphs = ChapterWordIndex(
  id: 'p',
  totalWords: 1000,
  matter: MatterPlacement.body,
  blockStarts: Int32List.fromList([for (var i = 0; i < 100; i++) i * 10]),
);

const _minute = 60000;
const _chapterMs = 40 * _minute;

/// The world of the match-change scenarios: a linked book whose 8 chapters
/// are matched one to one.
final class _CorrectionWorld {
  _CorrectionWorld(this.world, this.audio, this.texts, this.matcher);

  final CompanionLinkWorld world;
  final CorrectionAudio audio;
  final CorrectionTexts texts;
  final ChapterMatcher matcher;
  late final store = CorrectionPointStore(world.db);
  static const book = 'book-dracula';
}

Future<_CorrectionWorld> _correctionWorld(ScenarioContext ctx) async {
  final existing = ctx.state['correction.world'] as _CorrectionWorld?;
  if (existing != null) return existing;
  final world = CompanionLinkWorld.create();
  addTearDown(world.dispose);
  final audio = CorrectionAudio()..titles = chapterNames(8);
  final texts = CorrectionTexts()..titles = chapterNames(8);
  final made = _CorrectionWorld(
    world,
    audio,
    texts,
    ChapterMatcher(
      database: world.db,
      audio: AudioChapterSource(audio),
      texts: texts,
    ),
  );
  await world.addBook('Dracula');
  await world.db
      .into(world.db.companionTexts)
      .insert(
        CompanionTextsCompanion.insert(
          id: 'text-1',
          bookId: const Value(_CorrectionWorld.book),
          format: 'epub',
          title: 'T',
          sourceKind: 'device',
          size: 1,
          sha256: 'x',
          convertedVersion: 1,
          importedAt: DateTime.utc(2026, 1, 1),
        ),
      );
  await made.matcher.ensure(_CorrectionWorld.book);
  return ctx.state['correction.world'] = made;
}

Future<void> _mark(
  CorrectionPointStore store,
  String book,
  int chapter,
  int ms,
  int paragraph,
) async {
  final out = await store.add(
    bookId: book,
    audioChapter: chapter,
    audioMs: ms,
    word: 10 * (paragraph - 1) + 1,
    chapter: _paragraphs,
    durationMs: _chapterMs,
  );
  expect(out.status, CorrectionStatus.stored);
}

Future<void> _twoPoints(CorrectionPointStore store, String book, int c) async {
  await _mark(store, book, c, 10 * _minute, 30);
  await _mark(store, book, c, 20 * _minute, 60);
}

List<(int, int)> _shapeOf(List<TextCorrectionPoint> points) => [
  for (final p in points) (p.audioMs, p.wordOffset),
];

/// The backup device of the restart and backup scenarios.
Future<CompanionBackupDevice> _device(ScenarioContext ctx) async {
  final existing = ctx.state['correction.device'] as CompanionBackupDevice?;
  if (existing != null) return existing;
  final d = CompanionBackupDevice();
  addTearDown(d.close);
  await d.book('x');
  await d.link('x');
  return ctx.state['correction.device'] = d;
}

void _defineCorrectionSteps(StepRegistry registry) {
  registry
    ..define('points exist at audio 10:00 to paragraph 30 and audio 20:00 to '
        'paragraph 60', (ctx, args) async {
      final w = await _correctionWorld(ctx);
      await _twoPoints(w.store, _CorrectionWorld.book, 5);
    })
    ..define('the user marks audio 15:00 as paragraph 70', (ctx, args) async {
      final w = await _correctionWorld(ctx);
      await _mark(w.store, _CorrectionWorld.book, 5, 15 * _minute, 70);
    })
    ..define('the 20:00 point is replaced and the points remain increasing in '
        'both audio and text', (ctx, args) async {
      final w = await _correctionWorld(ctx);
      final points = await w.store.pointsFor(_CorrectionWorld.book, 5);
      expect(_shapeOf(points), [(10 * _minute, 291), (15 * _minute, 691)]);
    })
    ..define('a chapter has two correction points', (ctx, args) async {
      final d = await _device(ctx);
      await _twoPoints(CorrectionPointStore(d.db), 'x', 2);
      expect((await d.data('x')).corrections, 2);
    })
    ..define('the app is force-quit and reopened', (ctx, args) async {
      final d = await _device(ctx);
      ctx.state['correction.reopened'] = d.reopenDatabase();
    })
    ..define('the estimate still uses both points', (ctx, args) async {
      final db = ctx.state['correction.reopened']! as LibraryDatabase;
      addTearDown(db.close);
      // The estimate (task 3.19) reads exactly this: the chapter's points,
      // strictly increasing in both axes.
      final points = await CorrectionPointStore(db).pointsFor('x', 2);
      expect(_shapeOf(points), [(10 * _minute, 291), (20 * _minute, 591)]);
    })
    ..define('a backup is exported and restored with the text file '
        'reattached', (ctx, args) async {
      final a = await _device(ctx);
      // The scenario has no Given: the chapter gets its two points here.
      if ((await a.data('x')).corrections == 0) {
        await _twoPoints(CorrectionPointStore(a.db), 'x', 2);
      }
      final backup = await a.export();
      final b = CompanionBackupDevice();
      addTearDown(b.close);
      await b.import(backup, BackupImportMode.replace);
      final out = await b.service.reattachFile(
        'x',
        await b.pick('again.epub', b.fixture('sample-book.epub')),
      );
      expect(out, isA<CompanionReattached>(), reason: '$out');
      ctx.state['correction.restored'] = b;
    })
    ..define('the correction points are restored', (ctx, args) async {
      final b = ctx.state['correction.restored']! as CompanionBackupDevice;
      final points = await CorrectionPointStore(b.db).pointsFor('x', 2);
      expect(_shapeOf(points), [(10 * _minute, 291), (20 * _minute, 591)]);
    })
    ..define('the user changes audio chapter 5 to match a different text '
        'chapter', (ctx, args) async {
      final w = await _correctionWorld(ctx);
      // The scenario has no Given: chapter 5 gets its points here.
      await _twoPoints(w.store, _CorrectionWorld.book, 5);
      await w.matcher.setTextChapter(_CorrectionWorld.book, 5, 6);
    })
    ..define('the correction points of chapter 5 are removed', (
      ctx,
      args,
    ) async {
      final w = await _correctionWorld(ctx);
      expect(await w.store.pointsFor(_CorrectionWorld.book, 5), isEmpty);
    })
    ..define('chapters 3 and 5 each have correction points', (ctx, args) async {
      final w = await _correctionWorld(ctx);
      await _twoPoints(w.store, _CorrectionWorld.book, 3);
      await _twoPoints(w.store, _CorrectionWorld.book, 5);
      ctx.state['correction.before3'] = await w.store.pointsFor(
        _CorrectionWorld.book,
        3,
      );
    })
    ..define('the user changes only the match of audio chapter 5', (
      ctx,
      args,
    ) async {
      final w = await _correctionWorld(ctx);
      await w.matcher.setTextChapter(_CorrectionWorld.book, 5, 6);
    })
    ..define('the correction points of chapter 3 are unchanged', (
      ctx,
      args,
    ) async {
      final w = await _correctionWorld(ctx);
      final now = await w.store.pointsFor(_CorrectionWorld.book, 3);
      expect(now, ctx.state['correction.before3']);
      expect(now, hasLength(2));
      expect(await w.store.pointsFor(_CorrectionWorld.book, 5), isEmpty);
    });
}

// ---------------------------------------------------------------------------
// Piecewise estimate and the very short chapter rule (task 3.19)
// ---------------------------------------------------------------------------

/// The estimate of the "Add a point" scenario: 100 paragraphs of 10 words
/// over 40 minutes, one correction point stored through the real store.
final class _PointWorld {
  _PointWorld(this.chapterIndex);

  final WordIndex chapterIndex;
  late int estimatedMs;
  late ChapterEstimate before;
  late ChapterEstimate after;
}

void _definePiecewiseSteps(StepRegistry registry) {
  registry
    ..define(
      'the estimate puts the audio at paragraph 20 while the narrator is '
      'reading paragraph 35',
      (ctx, args) async {
        final w = await _correctionWorld(ctx);
        final world = _PointWorld(
          WordIndex(converterVersion: 1, chapters: [_paragraphs]),
        );
        world.before = buildChapterEstimate(
          index: world.chapterIndex,
          origin: AudioChapterOrigin.metadata,
          durationMs: _chapterMs,
          textChapter: 0,
        );
        // Where the proportional estimate says paragraph 20 (block 19) is.
        world.estimatedMs = world.before.msOfBlock(0, 19);
        expect(world.before.at(world.estimatedMs)!.block, 19);
        ctx.state['piecewise.world'] = world;
        expect(w.store, isNotNull);
      },
    )
    ..define('the user taps paragraph 35 and chooses "I\'m hearing this"', (
      ctx,
      args,
    ) async {
      final w = await _correctionWorld(ctx);
      final world = ctx.state['piecewise.world']! as _PointWorld;
      // The tap stores the first word of paragraph 35 at the audio position
      // the user is at (where the estimate showed paragraph 20).
      final word = world.before.firstWordOfBlock(0, 34);
      expect(word, 341);
      final out = await w.store.add(
        bookId: _CorrectionWorld.book,
        audioChapter: 6,
        audioMs: world.estimatedMs,
        word: word,
        chapter: _paragraphs,
        durationMs: _chapterMs,
      );
      expect(out.status, CorrectionStatus.stored);
      world.after = buildChapterEstimate(
        index: world.chapterIndex,
        origin: AudioChapterOrigin.metadata,
        durationMs: _chapterMs,
        textChapter: 0,
        points: await w.store.pointsFor(_CorrectionWorld.book, 6),
      );
    })
    ..define(
      'the marker moves to paragraph 35 and later positions interpolate from '
      'there to the chapter end',
      (ctx, args) {
        final world = ctx.state['piecewise.world']! as _PointWorld;
        expect(world.after.kind, EstimateKind.corrected);
        expect(world.after.at(world.estimatedMs)!.block, 34);
        // Later positions run linearly from the point to the chapter end:
        // halfway between them is halfway between word 341 and word 1000.
        final mid = (world.estimatedMs + _chapterMs) ~/ 2;
        expect(world.after.at(mid)!.word, ((341 + 1000) / 2).ceil());
        expect(world.after.at(_chapterMs)!.word, 1000);
        var last = 0;
        for (var ms = world.estimatedMs; ms <= _chapterMs; ms += 10000) {
          final word = world.after.at(ms)!.word;
          expect(word, greaterThanOrEqualTo(last));
          last = word;
        }
      },
    )
    ..define('a matched chapter of 20 seconds', (ctx, args) {
      final w = _mapWorld(ctx, 3);
      expect(w.chapterAudio.durationMs, 20000);
      ctx.state['piecewise.short'] = buildChapterEstimate(
        index: w.index,
        origin: AudioChapterOrigin.metadata,
        durationMs: w.chapterAudio.durationMs,
        textChapter: w.index.chapters.indexOf(w.chapter),
      );
    })
    ..define('it plays', (ctx, args) {
      final e = ctx.state['piecewise.short']! as ChapterEstimate;
      // Every second of the chapter, as the Text tab samples it.
      ctx.state['piecewise.played'] = [
        for (var ms = 0; ms <= 20000; ms += 1000) e.at(ms),
      ];
    })
    ..define('the reader shows its start and does not scroll within it', (
      ctx,
      args,
    ) {
      final e = ctx.state['piecewise.short']! as ChapterEstimate;
      expect(e.kind, EstimateKind.startOnly);
      expect(e.hasEstimate, isFalse);
      expect(e.matchedChapter, isNotNull);
      expect(e.map!.blockAt(0), 0);
      expect(
        (ctx.state['piecewise.played']! as List<EstimatedPosition?>).every(
          (p) => p == null,
        ),
        isTrue,
        reason: 'no position, so no marker and no scroll',
      );
    });
}

/// The auto-scroll scenarios' world (TXT-320): the real policy on a fake
/// clock beside the real follow controller, and the reader's viewport as the
/// app would report it.
final class _ScrollWorld {
  _ScrollWorld() {
    controller.commands.listen(jumps.add);
    controller
      ..matchesChanged(FollowMatches(List<int?>.generate(8, (i) => i)))
      ..audioChapterChanged(4)
      ..textOpened();
    sample(inZone); // held: the open jump is in flight
    controller.jumpSettled(jumps.last.id);
    policy.followJumpLanded();
    clock += const Duration(seconds: 3);
    jumps.clear();
  }

  Duration clock = Duration.zero;
  late final AutoScrollPolicy policy = AutoScrollPolicy(now: () => clock);
  final TextFollowController controller = TextFollowController();
  final List<FollowJump> jumps = [];
  final List<ScrollCommand> commands = [];
  bool reducedMotion = false;
  int chapter = 4;
  int block = 10;

  static const inZone = ViewportFacts(markerFraction: 0.4, blockInView: true);

  /// One 1 Hz sample; finishes any command at once, like an instant reader.
  ScrollCommand? sample(ViewportFacts view, {int? atBlock}) {
    clock += const Duration(seconds: 1);
    block = atBlock ?? block;
    final c = policy.sample(
      following: controller.state.following,
      position: EstimatedPosition(
        chapter: chapter,
        block: block,
        word: block * 100 + 1,
        blockFraction: 0.25,
      ),
      viewport: view,
      jumpInFlight: controller.state.jumpPending,
      reducedMotion: reducedMotion,
    );
    if (c != null) {
      commands.add(c);
      policy.scrollFinished(c.id);
    }
    return c;
  }
}

const _scrollKey = 'estimate.scrollWorld';

_ScrollWorld _scrollWorld(ScenarioContext ctx) =>
    (ctx.state[_scrollKey] as _ScrollWorld?) ??
    (ctx.state[_scrollKey] = _ScrollWorld());

/// The steps of the scroll policy (task 3.20).
void _defineScrollSteps(StepRegistry registry) {
  registry
    ..define(
      'the reader is following and the estimated paragraph is inside the '
      'comfortable zone',
      (ctx, args) {
        final w = _scrollWorld(ctx);
        expect(w.controller.state.following, isTrue);
        expect(w.sample(_ScrollWorld.inZone), isNull);
      },
    )
    ..define('the audio advances a few seconds', (ctx, args) {
      final w = _scrollWorld(ctx);
      for (var i = 0; i < 4; i++) {
        w.sample(_ScrollWorld.inZone);
      }
    })
    ..define('the reader does not scroll', (ctx, args) {
      expect(_scrollWorld(ctx).commands, isEmpty);
    })
    ..define('the estimated paragraph moves below the comfortable zone', (
      ctx,
      args,
    ) {
      final w = _scrollWorld(ctx);
      expect(
        w.sample(
          const ViewportFacts(markerFraction: 0.8, blockInView: true),
          atBlock: 14,
        ),
        isNotNull,
      );
    })
    ..define(
      'the reader scrolls once with a short ease so that paragraph sits near '
      'the upper third of the text area',
      (ctx, args) {
        final w = _scrollWorld(ctx);
        expect(w.commands, hasLength(1));
        final c = w.commands.single;
        expect(c.block, 14);
        expect(c.animated, isTrue);
        expect(c.duration, const Duration(milliseconds: 400));
        expect(c.viewportAnchor, closeTo(0.3, 0.05));
      },
    )
    ..define(
      'the user seeks back 5 seconds and the estimated paragraph is still in '
      'view',
      (ctx, args) {
        final w = _scrollWorld(ctx);
        w.sample(_ScrollWorld.inZone, atBlock: 12);
        w.commands.clear();
        w.sample(
          const ViewportFacts(markerFraction: 0.1, blockInView: true),
          atBlock: 11,
        );
      },
    )
    ..define('the system asks for reduced motion', (ctx, args) {
      _scrollWorld(ctx).reducedMotion = true;
    })
    ..define('auto-scroll is needed', (ctx, args) {
      final w = _scrollWorld(ctx);
      expect(
        w.sample(
          const ViewportFacts(markerFraction: 0.8, blockInView: true),
          atBlock: 14,
        ),
        isNotNull,
      );
    })
    ..define('the reader moves without animation and with the same dead band', (
      ctx,
      args,
    ) {
      final w = _scrollWorld(ctx);
      expect(w.commands, hasLength(1));
      expect(w.commands.single.animated, isFalse);
      expect(w.commands.single.duration, Duration.zero);
      w.clock += const Duration(seconds: 3);
      // The same zone edges as without reduced motion: inside is quiet.
      expect(
        w.sample(const ViewportFacts(markerFraction: 0.65, blockInView: true)),
        isNull,
      );
      expect(
        w.sample(const ViewportFacts(markerFraction: 0.66, blockInView: true)),
        isNotNull,
      );
    })
    ..define('the user scrolled by hand inside chapter 4', (ctx, args) {
      final w = _scrollWorld(ctx);
      w.controller.readerScrolled(4, byUser: true);
      expect(w.controller.state.following, isFalse);
    })
    ..define('the audio enters chapter 5', (ctx, args) {
      final w = _scrollWorld(ctx);
      w.controller.audioChapterChanged(5);
      w.chapter = 5;
      w.block = 0;
      w.sample(const ViewportFacts.notLaidOut());
    })
    ..define('the reader does not move and following stays off', (ctx, args) {
      final w = _scrollWorld(ctx);
      expect(w.jumps, isEmpty, reason: 'no jump to the new chapter');
      expect(w.commands, isEmpty, reason: 'no scroll either');
      expect(w.controller.state.following, isFalse);
    });
}
