// The estimate with the listener's own points and those found by listening
// (locate-by-listening task 5.2, design D7): the source uses both, the own
// ones win, and without heard points it is what it was before them.
@Timeout(Duration(seconds: 30))
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/companion_backup_device.dart';

const _minute = 60000;
const _duration = 40 * _minute;

/// 100 paragraphs of ten words.
final _chapter = ChapterWordIndex(
  id: 'c',
  totalWords: 1000,
  matter: MatterPlacement.body,
  blockStarts: Int32List.fromList([for (var i = 0; i < 100; i++) i * 10]),
);
final _index = WordIndex(converterVersion: 1, chapters: [_chapter]);

void main() {
  late CompanionBackupDevice device;
  late LibraryDatabase db;
  setUp(() async {
    device = CompanionBackupDevice();
    db = device.db;
    await device.book('x');
    await device.link('x');
  });
  tearDown(() => device.close());

  Future<void> mark(int minute, int word) async {
    await CorrectionPointStore(db).add(
      bookId: 'x',
      audioChapter: 0,
      audioMs: minute * _minute,
      word: word,
      chapter: _chapter,
      durationMs: _duration,
    );
  }

  Future<HeardPointOutcome> hear(int minute, int word, {int second = 0}) =>
      HeardPointStore(db).add(
        bookId: 'x',
        audioChapter: 0,
        audioMs: minute * _minute,
        word: word,
        chapter: _chapter,
        durationMs: _duration,
        now: DateTime.utc(2026, 12, 27, 10, 0, second),
      );

  Future<ChapterEstimate> estimate({
    AudioChapterOrigin origin = AudioChapterOrigin.metadata,
  }) => ChapterEstimateSource(db).estimate(
    bookId: 'x',
    audioChapter: 0,
    index: _index,
    origin: origin,
    durationMs: _duration,
    textChapter: origin == AudioChapterOrigin.wholeBook ? null : 0,
  );

  /// The estimate as it was before there were heard points.
  Future<ChapterEstimate> ownOnly() async => buildChapterEstimate(
    index: _index,
    origin: AudioChapterOrigin.metadata,
    durationMs: _duration,
    textChapter: 0,
    points: await CorrectionPointStore(db).pointsFor('x', 0),
  );

  void sameEverywhere(ChapterEstimate a, ChapterEstimate b) {
    expect((a.kind, a.points, a.reason), (b.kind, b.points, b.reason));
    for (var ms = -1000; ms <= _duration + 1000; ms += 977) {
      expect(a.at(ms), b.at(ms), reason: '$ms');
    }
    for (var block = 0; block < 100; block++) {
      expect(a.msOfBlock(0, block), b.msOfBlock(0, block));
    }
  }

  test('passes through both kinds, and says how many', () async {
    await mark(10, 300);
    await hear(20, 700);
    final e = await estimate();
    expect((e.kind, e.points), (EstimateKind.corrected, 2));
    expect(e.at(10 * _minute)!.word, 300);
    expect(e.at(20 * _minute)!.word, 700);
    expect(e.at(15 * _minute)!.word, 500);
  });

  test('a heard point alone corrects the estimate', () async {
    expect((await estimate()).kind, EstimateKind.proportional);
    await hear(20, 700);
    final e = await estimate();
    expect((e.kind, e.points), (EstimateKind.corrected, 1));
    expect(e.at(20 * _minute)!.word, 700);
  });

  test('property: without heard points it is the estimate of the own points, '
      'at every moment', () async {
    final random = Random(502);
    sameEverywhere(await estimate(), await ownOnly());
    for (var i = 0; i < 12; i++) {
      await mark(1 + random.nextInt(39), 1 + random.nextInt(999));
      sameEverywhere(await estimate(), await ownOnly());
    }
  });

  test('undo gives the estimate from before, exactly', () async {
    await mark(10, 300);
    await hear(20, 700);
    final before = await estimate();
    final out = await hear(18, 800, second: 1);
    expect((await estimate()).at(18 * _minute)!.word, 800);
    expect(await HeardPointStore(db).undo(out.undo!), isTrue);
    sameEverywhere(await estimate(), before);
  });

  test('a row that contradicts an own point, however it came there, never '
      'moves the estimate', () async {
    await mark(20, 500);
    await db.customStatement(
      'INSERT INTO text_heard_points (book_id, audio_chapter_id, audio_ms, '
      "text_block, word_offset, created_at) VALUES ('x', '0', "
      '${10 * _minute}, 60, 600, 1)',
    );
    sameEverywhere(await estimate(), await ownOnly());
  });

  test(
    'a whole-book estimate uses them only while it is switched on',
    () async {
      await hear(20, 700);
      final flag = WholeBookEstimateStore(db);
      Future<ChapterEstimate> read() =>
          estimate(origin: AudioChapterOrigin.wholeBook);
      expect((await read()).reason, NoEstimateReason.wholeBookOff);
      await flag.set('x', on: true);
      final on = await read();
      expect(on.kind, EstimateKind.wholeBook);
      expect(on.at(20 * _minute)!.word, 700);
      await flag.set('x', on: false);
      expect((await read()).kind, EstimateKind.none);
      expect(await HeardPointStore(db).pointsFor('x', 0), hasLength(1));
    },
  );

  test('watch follows a heard point, its undo and an own point that beats '
      'it, one estimate for each', () async {
    final words = <int>[];
    final sub = ChapterEstimateSource(db)
        .watch(
          bookId: 'x',
          audioChapter: 0,
          index: _index,
          origin: AudioChapterOrigin.metadata,
          durationMs: _duration,
          textChapter: 0,
        )
        .listen((e) => words.add(e.at(20 * _minute)!.word));
    addTearDown(sub.cancel);
    await pumpEventQueue();
    expect(words, [500]);
    final out = await hear(20, 700);
    await pumpEventQueue();
    expect(words, [500, 700]);
    await HeardPointStore(db).undo(out.undo!);
    await pumpEventQueue();
    expect(words, [500, 700, 500]);
    await hear(20, 700);
    await pumpEventQueue();
    await mark(20, 600);
    await pumpEventQueue();
    expect(words, [500, 700, 500, 700, 600]);
  });
}
