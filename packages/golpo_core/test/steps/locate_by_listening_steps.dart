/// Steps of `features/locate-by-listening/` that run without a screen.
///
/// A step that throws [UnimplementedError] belongs to a scenario that is still
/// deferred; the task that implements the scenario makes it real.
library;

import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/companion_backup_device.dart';
import '../support/companion_link_world.dart';
import '../support/correction_points_support.dart';
import '../support/playback_backup_device.dart';
import 'registry.dart';

/// Registers the locate-by-listening steps.
void registerLocateByListeningSteps(StepRegistry registry) {
  for (final text in _deferred) {
    registry.define(text, (ctx, args) => throw UnimplementedError(text));
  }
  _definePointSteps(registry);
  registry
    ..define('a backup made while the switch was on', (ctx, args) async {
      final world = _SwitchBackup.of(ctx);
      await ListeningSetting(world.source.settingsStore).setOn(on: true);
      expect(await ListeningSetting(world.source.settingsStore).isOn(), isTrue);
    })
    ..define('it is restored on another device', (ctx, args) async {
      final world = _SwitchBackup.of(ctx);
      await world.target.import(
        await world.source.export(),
        BackupImportMode.merge,
      );
    })
    ..define('the switch is off there', (ctx, args) async {
      final world = _SwitchBackup.of(ctx);
      expect(
        await ListeningSetting(world.target.settingsStore).isOn(),
        isFalse,
      );
      // The row is not even in the restored settings.
      expect(
        await world.target.settingsStore.getString(listeningSettingKey),
        isNull,
      );
    });
}

/// Two devices: the first makes the backup, the second restores it.
final class _SwitchBackup {
  final PlaybackBackupDevice source = PlaybackBackupDevice();
  final PlaybackBackupDevice target = PlaybackBackupDevice();

  static _SwitchBackup of(ScenarioContext ctx) {
    final existing = ctx.state['listeningBackup'] as _SwitchBackup?;
    if (existing != null) return existing;
    final world = _SwitchBackup();
    addTearDown(() async {
      await world.source.close();
      await world.target.close();
    });
    return ctx.state['listeningBackup'] = world;
  }
}

// ---------------------------------------------------------------------------
// The automatic points (tasks 5.1 and 5.2)
// ---------------------------------------------------------------------------

/// A chapter of 100 paragraphs of 10 words: paragraph N is block N - 1.
final _paragraphs = ChapterWordIndex(
  id: 'p',
  totalWords: 1000,
  matter: MatterPlacement.body,
  blockStarts: Int32List.fromList([for (var i = 0; i < 100; i++) i * 10]),
);

const _minute = 60000;
const _chapterMs = 40 * _minute;

/// A linked book of eight chapters, matched one to one.
final class _PointWorld {
  _PointWorld(this.world);

  final CompanionLinkWorld world;
  late final String book;
  late final CompanionTextLink text;
  late final ChapterMatcher matcher = ChapterMatcher(
    database: world.db,
    audio: AudioChapterSource(CorrectionAudio()..titles = chapterNames(8)),
    texts: CorrectionTexts()..titles = chapterNames(8),
  );
  late final own = CorrectionPointStore(world.db);
  late final heard = HeardPointStore(world.db);
  HeardPointOutcome? outcome;
  List<TextCorrectionPoint> before = const [];
}

Future<_PointWorld> _pointWorld(ScenarioContext ctx) async {
  final existing = ctx.state['listening.points'] as _PointWorld?;
  if (existing != null) return existing;
  final world = CompanionLinkWorld.create();
  addTearDown(world.dispose);
  final w = _PointWorld(world)..book = await world.addBook('Dracula');
  final outcome = await world.service
      .link(
        await world.pick('b.epub', world.fixture('sample-book.epub')),
        bookId: w.book,
      )
      .outcome;
  w.text = (outcome as CompanionLinked).link;
  await w.matcher.ensure(w.book);
  return ctx.state['listening.points'] = w;
}

int _firstWordOf(int paragraph) => 10 * (paragraph - 1) + 1;

Future<void> _mark(
  LibraryDatabase db,
  String book,
  int chapter,
  int minute,
  int paragraph,
) async {
  final out = await CorrectionPointStore(db).add(
    bookId: book,
    audioChapter: chapter,
    audioMs: minute * _minute,
    word: _firstWordOf(paragraph),
    chapter: _paragraphs,
    durationMs: _chapterMs,
  );
  expect(out.status, CorrectionStatus.stored);
}

Future<HeardPointOutcome> _hear(
  LibraryDatabase db,
  String book,
  int chapter,
  int minute,
  int paragraph,
) => HeardPointStore(db).add(
  bookId: book,
  audioChapter: chapter,
  audioMs: minute * _minute,
  word: _firstWordOf(paragraph),
  chapter: _paragraphs,
  durationMs: _chapterMs,
);

List<(int, int)> _shapeOf(List<TextCorrectionPoint> points) => [
  for (final p in points) (p.audioMs ~/ _minute, p.wordOffset),
];

/// The estimate of audio chapter 2 of book `x`, whose text chapter has the
/// 100 paragraphs, as the Text tab asks for it.
Future<ChapterEstimate> _estimate(LibraryDatabase db) =>
    ChapterEstimateSource(db).estimate(
      bookId: 'x',
      audioChapter: 2,
      index: WordIndex(converterVersion: 1, chapters: [_paragraphs]),
      origin: AudioChapterOrigin.metadata,
      durationMs: _chapterMs,
      textChapter: 0,
    );

void _definePointSteps(StepRegistry registry) {
  registry
    ..define('a place was found by listening', (ctx, args) async {
      final d = CompanionBackupDevice();
      addTearDown(d.close);
      await d.book('x');
      await d.link('x');
      // The plain proportion says paragraph 30 at 12:00.
      expect((await _estimate(d.db)).at(12 * _minute)!.block, 29);
      final out = await _hear(d.db, 'x', 2, 12, 70);
      expect(out.status, HeardPointStatus.stored);
      expect((await _estimate(d.db)).at(12 * _minute)!.block, 69);
      ctx.state['listening.device'] = d;
    })
    ..define('Golpo is closed and opened again', (ctx, args) {
      final d = ctx.state['listening.device']! as CompanionBackupDevice;
      final db = d.reopenDatabase();
      addTearDown(db.close);
      ctx.state['listening.reopened'] = db;
    })
    ..define('the estimate still uses it', (ctx, args) async {
      final db = ctx.state['listening.reopened']! as LibraryDatabase;
      final estimate = await _estimate(db);
      expect(estimate.kind, EstimateKind.corrected);
      expect(estimate.at(12 * _minute)!.block, 69);
    })
    ..define('the listener marked 10:00 as paragraph 30', (ctx, args) async {
      final w = await _pointWorld(ctx);
      await _mark(w.world.db, w.book, 2, 10, 30);
      w.before = await w.own.pointsFor(w.book, 2);
    })
    ..define('listening at 12:00 finds paragraph 25', (ctx, args) async {
      final w = await _pointWorld(ctx);
      w.outcome = await _hear(w.world.db, w.book, 2, 12, 25);
    })
    ..define(
      "the listener's point is unchanged and the automatic one is not stored",
      (ctx, args) async {
        final w = await _pointWorld(ctx);
        expect(w.outcome!.status, HeardPointStatus.contradictsOwn);
        expect(w.before, hasLength(1));
        expect(await w.own.pointsFor(w.book, 2), w.before);
        expect(await w.heard.pointsFor(w.book, 2), isEmpty);
      },
    )
    ..define('an automatic point at 12:00 for paragraph 40', (ctx, args) async {
      final w = await _pointWorld(ctx);
      final out = await _hear(w.world.db, w.book, 2, 12, 40);
      expect(out.status, HeardPointStatus.stored);
      expect(await w.heard.pointsFor(w.book, 2), hasLength(1));
    })
    ..define('the listener marks 11:00 as paragraph 50', (ctx, args) async {
      final w = await _pointWorld(ctx);
      await _mark(w.world.db, w.book, 2, 11, 50);
    })
    ..define("the listener's point is stored and the automatic one is gone", (
      ctx,
      args,
    ) async {
      final w = await _pointWorld(ctx);
      expect(_shapeOf(await w.own.pointsFor(w.book, 2)), [
        (11, _firstWordOf(50)),
      ]);
      expect(await w.heard.pointsFor(w.book, 2), isEmpty);
    })
    ..define('a backup is made and restored', (ctx, args) async {
      final a = CompanionBackupDevice();
      addTearDown(a.close);
      await a.book('x');
      await a.link('x');
      // The scenario has no Given: the chapter gets one of each kind here.
      await _mark(a.db, 'x', 2, 10, 30);
      final heard = await _hear(a.db, 'x', 2, 12, 40);
      expect(heard.status, HeardPointStatus.stored);
      final b = CompanionBackupDevice();
      addTearDown(b.close);
      await b.import(await a.export(), BackupImportMode.replace);
      ctx.state['listening.restored'] = b.db;
    })
    ..define(
      "the listener's own points are there and the automatic ones are not",
      (ctx, args) async {
        final db = ctx.state['listening.restored']! as LibraryDatabase;
        expect(_shapeOf(await CorrectionPointStore(db).pointsFor('x', 2)), [
          (10, _firstWordOf(30)),
        ]);
        expect(await db.select(db.textHeardPoints).get(), isEmpty);
      },
    )
    ..define('chapters 3 and 5 have automatic points', (ctx, args) async {
      final w = await _pointWorld(ctx);
      for (final chapter in [3, 5]) {
        await _hear(w.world.db, w.book, chapter, 10, 30);
        await _hear(w.world.db, w.book, chapter, 20, 60);
        expect(await w.heard.pointsFor(w.book, chapter), hasLength(2));
      }
      w.before = await w.heard.pointsFor(w.book, 3);
    })
    ..define('the match of chapter 5 changes', (ctx, args) async {
      final w = await _pointWorld(ctx);
      await w.matcher.setTextChapter(w.book, 5, 6);
    })
    ..define(
      'the automatic points of chapter 5 are gone and those of chapter 3 stay',
      (ctx, args) async {
        final w = await _pointWorld(ctx);
        expect(await w.heard.pointsFor(w.book, 5), isEmpty);
        expect(await w.heard.pointsFor(w.book, 3), w.before);
      },
    )
    ..define('the text is unlinked and its file is kept', (ctx, args) async {
      final w = await _pointWorld(ctx);
      // The scenario has no Given: the chapter gets one of each kind here.
      await _mark(w.world.db, w.book, 2, 10, 30);
      await _hear(w.world.db, w.book, 2, 12, 40);
      w.before = await w.own.pointsFor(w.book, 2);
      await w.world.service.unlink(w.book, choice: UnlinkChoice.keepFile);
    })
    ..define(
      "the automatic points are gone and the listener's own points are kept "
      'for a new link',
      (ctx, args) async {
        final w = await _pointWorld(ctx);
        final db = w.world.db;
        expect(await db.select(db.textHeardPoints).get(), isEmpty);
        await w.world.service.linkUnlinkedText(w.text.id, bookId: w.book);
        expect(w.before, hasLength(1));
        expect(await w.own.pointsFor(w.book, 2), w.before);
        expect(await w.heard.pointsFor(w.book, 2), isEmpty);
      },
    );
}

/// Steps of scenarios that are still deferred.
const _deferred = <String>[
  'a recognition is running',
  'the listener switches the feature off',
  'the recognition is cancelled and no place is stored',
  'a book paused at 12:00 of a chapter',
  'Golpo listens',
  "the audio given to the system is 11:45 to 12:00 of that book's file",
  'the device is offline and the language data is installed',
  'the listener asks for "Find my place"',
  'the place is found as when online',
  'a recognition ends, with or without a result',
  'neither the audio window nor the recognised words are in the database, the logs, a backup or a file',
  'the part of the book before the position is not downloaded or its file is missing',
  'Golpo would listen',
  'no recognition starts, and on request the listener reads that this part is not on the device',
  'the sleep timer is fading the sound or has just paused the book',
  'the Text tab is showing',
  'no recognition starts',
  'the listener leaves the app or the screen goes off',
  'the recognition is cancelled and nothing changes',
  'a recognition that a pause started',
  'the listener plays on, seeks or opens another book',
  'a place was found at 12:00 of the chapter',
  'the listener pauses at 12:40',
  'no recognition runs',
  'the device is in low power mode',
  'the listener pauses with the Text tab showing',
  'no recognition runs, and "Find my place" still works',
  'the device reports that it is hot',
  'a recognition has no result after 10 seconds',
  'it is cancelled, nothing changes and the controls worked all the time',
  'the estimate is 40 paragraphs behind the narrator',
  'the listener pauses and the words are found once in the matched chapter',
  'the marker moves to the paragraph being read and later positions follow from there',
  'the recognised words stand in two places of the text',
  'the search ends',
  'the result is not sure and the estimate does not change',
  'the window holds only music, silence or words that are not in the text',
  'the estimate does not change',
];
