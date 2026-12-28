// Tests of the piecewise-linear position map, the very short chapter rule and
// the whole-book estimate (add-companion-texts task 3.19): zero, one and many
// correction points, hostile input, the no-chapters case, the per-book switch
// and the estimate source.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/companion_backup_device.dart';
import '../../support/estimate_book_fixture.dart';
import '../../support/estimate_book_index.dart';

final bool _underGate = Platform.environment['GOLPO_GATE'] == '1';
final double _budgetMs = budgetOf(_underGate ? 5 : 1).toDouble();

ChapterWordIndex _chapter(
  List<int> blockWords, {
  MatterPlacement matter = MatterPlacement.body,
  String id = 'x',
}) {
  final starts = Int32List(blockWords.length);
  var total = 0;
  for (var i = 0; i < blockWords.length; i++) {
    starts[i] = total;
    total += blockWords[i];
  }
  return ChapterWordIndex(
    id: id,
    totalWords: total,
    matter: matter,
    blockStarts: starts,
  );
}

TextCorrectionPoint _p(int ms, int word, {String chapter = '0'}) =>
    TextCorrectionPoint(
      bookId: 'b',
      audioChapterId: chapter,
      audioMs: ms,
      textBlock: 0,
      wordOffset: word,
      createdAt: DateTime.utc(2026),
    );

/// 100 paragraphs of 10 words: paragraph N is block N - 1, first word
/// `10 * (N - 1) + 1`.
final _hundred = _chapter([for (var i = 0; i < 100; i++) 10]);
const _minute = 60000;
const _forty = 40 * _minute;

PositionMap _corrected(
  ChapterWordIndex chapter,
  int durationMs,
  List<TextCorrectionPoint> points,
) => PositionMap.withCorrections(
  chapter: chapter,
  durationMs: durationMs,
  points: points,
);

void _expectSame(PositionMap a, PositionMap b, int durationMs, int blocks) {
  for (var ms = -5; ms <= durationMs + 5; ms += max(1, durationMs ~/ 997)) {
    expect(a.wordAt(ms), b.wordAt(ms), reason: 'word at $ms');
    expect(a.blockAt(ms), b.blockAt(ms), reason: 'block at $ms');
    expect(a.estimate(ms), b.estimate(ms), reason: 'estimate at $ms');
  }
  for (var block = -1; block <= blocks; block++) {
    expect(a.msOfBlock(block), b.msOfBlock(block), reason: 'block $block');
  }
}

void main() {
  test(
    'the pace is the slope of the estimate, between points and at the ends',
    () {
      final index = WordIndex(converterVersion: 1, chapters: [_hundred]);
      // 1000 words in 40 minutes, 500 of them in the first 10.
      final estimate = buildChapterEstimate(
        index: index,
        origin: AudioChapterOrigin.metadata,
        durationMs: _forty,
        textChapter: 0,
        points: [_p(10 * _minute, 500)],
      );
      for (final (minute, words) in [(5, 500 / 600), (25, 500 / 1800)]) {
        final ms = minute * _minute + 700;
        final pace = estimate.blockPaceAt(ms);
        expect(pace, closeTo(words / 10, 1e-9));
        expect(
          estimate.at(ms + 1000)!.blockFraction -
              estimate.at(ms)!.blockFraction,
          closeTo(pace, 1e-9),
        );
      }
      expect(estimate.blockPaceAt(-1), greaterThan(0));
      expect(estimate.blockPaceAt(_forty), 0);
      expect(
        buildChapterEstimate(
          index: index,
          origin: AudioChapterOrigin.metadata,
          durationMs: _forty,
          textChapter: null,
        ).blockPaceAt(5),
        0,
      );
    },
  );

  group('zero correction points', () {
    test('the map is the proportional map', () {
      final rng = Random(319);
      for (var round = 0; round < 40; round++) {
        final words = [
          for (var i = 0; i < 1 + rng.nextInt(60); i++) rng.nextInt(40),
          100, // never a very short chapter
        ];
        final chapter = _chapter(words);
        final duration = 31000 + rng.nextInt(5 * 3600 * 1000);
        _expectSame(
          PositionMap.withCorrections(chapter: chapter, durationMs: duration),
          PositionMap.proportional(chapter: chapter, durationMs: duration),
          duration,
          words.length,
        );
      }
    });

    test('no points means proportional kind and no anchors', () {
      final map = PositionMap.withCorrections(
        chapter: _hundred,
        durationMs: _forty,
      );
      expect(map.correctionAnchors, 0);
      expect(map.wordAt(_forty ~/ 2), 500);
    });
  });

  group('one correction point', () {
    // The estimate puts the audio at paragraph 20 while the narrator reads
    // paragraph 35: at 20:00 the narrator is at paragraph 35 (word 341).
    final map = _corrected(_hundred, _forty, [_p(20 * _minute, 341)]);

    test('the word at the point is the point, its block is paragraph 35', () {
      expect(map.correctionAnchors, 1);
      expect(map.wordAt(20 * _minute), 341);
      expect(map.blockAt(20 * _minute), 34);
      expect(map.estimate(20 * _minute)!.block, 34);
    });

    test('before the point it runs from the start, after it to the end', () {
      // Segment 1: (0, 0) to (20:00, 341): at 10:00 offset 170.5 -> word 171.
      expect(map.wordAt(10 * _minute), 171);
      // Segment 2: (20:00, 341) to (40:00, 1000): at 30:00 offset 670.5.
      expect(map.wordAt(30 * _minute), 671);
      expect(map.wordAt(_forty), 1000);
      expect(map.wordAt(0), 1);
    });

    test('the inverse of the point block is at or just before the point', () {
      final ms = map.msOfBlock(34);
      expect(ms, lessThanOrEqualTo(20 * _minute));
      expect(ms, greaterThan(20 * _minute - 4000));
      expect(map.blockAt(ms), 34);
      expect(map.blockAt(ms - 1), 33);
    });

    test('monotonic and a round trip within one block everywhere', () {
      var last = 0;
      for (var ms = 0; ms <= _forty; ms += 997) {
        final w = map.wordAt(ms);
        expect(w, greaterThanOrEqualTo(last));
        last = w;
      }
      for (var b = 0; b < 100; b++) {
        expect(map.blockAt(map.msOfBlock(b)), b, reason: 'block $b');
      }
    });
  });

  group('many correction points', () {
    final points = [
      _p(5 * _minute, 61),
      _p(12 * _minute, 301),
      _p(13 * _minute, 311),
      _p(30 * _minute, 951),
    ];
    final map = _corrected(_hundred, _forty, points);

    test('the estimate passes exactly through every point', () {
      expect(map.correctionAnchors, 4);
      for (final p in points) {
        expect(map.wordAt(p.audioMs), p.wordOffset, reason: '${p.audioMs}');
        final block = (p.wordOffset - 1) ~/ 10;
        expect(map.blockAt(p.audioMs), block);
        // The point's block maps back to a moment at or just before it.
        final back = map.msOfBlock(block);
        expect(back, lessThanOrEqualTo(p.audioMs));
        expect(map.blockAt(back), block);
      }
    });

    test('each segment is linear between its points', () {
      // (12:00, 301) to (13:00, 311): ten words in a minute.
      expect(map.wordAt(12 * _minute + 6000), 302);
      expect(map.wordAt(12 * _minute + 30000), 306);
      // (13:00, 311) to (30:00, 951): 640 words in 17 minutes.
      expect(map.wordAt(21 * _minute + 30000), 311 + (8.5 * 640 / 17).ceil());
    });

    test('property: monotonic, in range, round trip within one block', () {
      final rng = Random(3190);
      for (var round = 0; round < 60; round++) {
        final words = [
          for (var i = 0; i < 2 + rng.nextInt(80); i++) 1 + rng.nextInt(30),
          100, // never a very short chapter
        ];
        final chapter = _chapter(words);
        final total = chapter.totalWords;
        final duration = 40000 + rng.nextInt(4 * 3600 * 1000);
        final raw = [
          for (var k = 0; k < rng.nextInt(12); k++)
            _p(rng.nextInt(duration + 20) - 10, rng.nextInt(total + 20) - 5),
        ];
        final map = _corrected(chapter, duration, raw);
        var last = 0;
        for (var ms = 0; ms <= duration; ms += max(1, duration ~/ 400)) {
          final w = map.wordAt(ms);
          expect(w, inInclusiveRange(1, total));
          expect(w, greaterThanOrEqualTo(last), reason: 'at $ms');
          last = w;
          final e = map.estimate(ms)!;
          expect(e.blockFraction, inInclusiveRange(0, 1));
          expect(e.block, chapter.blockOfWord(w));
        }
        for (var b = 0; b < words.length; b++) {
          if (words[b] == 0) continue;
          final ms = map.msOfBlock(b);
          expect(ms, inInclusiveRange(0, duration));
          expect(map.blockAt(ms), b, reason: 'block $b of $words');
        }
      }
    });

    test('200 points: a call stays within the budget', () {
      final chapter = _chapter([for (var i = 0; i < 20000; i++) 5]);
      const duration = 9 * 3600 * 1000;
      final many = [
        for (var i = 1; i <= 200; i++)
          _p(i * (duration ~/ 201), i * (chapter.totalWords ~/ 201)),
      ];
      final map = _corrected(chapter, duration, many);
      expect(map.correctionAnchors, 200);
      final watch = Stopwatch()..start();
      var calls = 0;
      for (var t = 0; t <= duration; t += 1000) {
        map.estimate(t);
        map.msOfBlock((t ~/ 1000) % 20000);
        calls += 2;
      }
      watch.stop();
      expect(watch.elapsedMicroseconds / 1000 / calls, lessThan(_budgetMs));
    });
  });

  group('hostile or odd correction points', () {
    test('unsorted, duplicates, out of range and the ends are sanitised', () {
      final map = _corrected(_hundred, _forty, [
        _p(30 * _minute, 701),
        _p(10 * _minute, 201),
        _p(10 * _minute, 201), // duplicate
        _p(10 * _minute, 250), // same audio, other word
        _p(0, 1), // the chapter start
        _p(_forty, 1000), // the chapter end
        _p(_forty + 5, 500), // past the end
        _p(-5, 5), // before the start
        _p(35 * _minute, 5000), // word past the end
        _p(36 * _minute, 0), // word 0
        _p(20 * _minute, 100), // word below the 10:00 point's 201: dropped
        _p(25 * _minute, 150), // earlier word than a kept one: dropped
      ]);
      // Kept after sorting by audio: 10:00/201, 20:00/100 is dropped (word
      // below 201), 30:00/701.
      expect(map.correctionAnchors, 2);
      expect(map.wordAt(10 * _minute), 201);
      expect(map.wordAt(30 * _minute), 701);
      var last = 0;
      for (var ms = 0; ms <= _forty; ms += 1000) {
        final w = map.wordAt(ms);
        expect(w, greaterThanOrEqualTo(last));
        last = w;
      }
    });

    test('points that coincide with the ends add nothing', () {
      final map = _corrected(_hundred, _forty, [_p(0, 0), _p(_forty, 1000)]);
      expect(map.correctionAnchors, 0);
    });

    test('a point at the last word before the end counts: the text is over '
        'there and the estimate stays', () {
      final map = _corrected(_hundred, _forty, [
        _p(20 * _minute, 400),
        _p(30 * _minute, 1000),
      ]);
      expect(map.correctionAnchors, 2);
      expect(map.wordAt(25 * _minute), 700);
      for (final minute in [30, 35, 40]) {
        final at = map.estimate(minute * _minute)!;
        expect((at.word, at.block, at.blockFraction), (1000, 99, 1));
        expect(map.paceAt(minute * _minute), 0);
      }
      // The inverse never looks into the part without words.
      for (var block = 0; block < 100; block++) {
        final ms = map.msOfBlock(block);
        expect(map.blockAt(ms), block);
        expect(ms, lessThan(30 * _minute));
      }
    });

    test('a point at word 1 after the start is a real anchor', () {
      final map = _corrected(_hundred, _forty, [_p(5 * _minute, 1)]);
      expect(map.correctionAnchors, 1);
      expect(map.wordAt(5 * _minute), 1);
      expect(map.wordAt(0), 1);
      expect(map.blockAt(5 * _minute), 0);
    });

    test('no estimate stays no estimate, whatever the points', () {
      final points = [_p(100, 5)];
      expect(
        _corrected(_chapter([0, 0]), _forty, points).noEstimate,
        NoEstimateReason.noWords,
      );
      expect(
        _corrected(_hundred, 0, points).noEstimate,
        NoEstimateReason.noDuration,
      );
      expect(_corrected(_hundred, -3, points).wordAt(100), 0);
    });
  });

  group('the very short chapter rule', () {
    test('the limits are 30 seconds and 100 words', () {
      expect(CompanionTextLimits.veryShortChapterMs, 30000);
      expect(CompanionTextLimits.veryShortChapterWords, 100);
    });

    PositionMap map(int words, int ms) =>
        PositionMap.withCorrections(chapter: _chapter([words]), durationMs: ms);

    test('under 30 seconds, whatever the words, shows the start only', () {
      final m = map(5000, 20000);
      expect(m.noEstimate, NoEstimateReason.veryShort);
      expect(m.hasEstimate, isFalse);
      expect(m.wordAt(15000), 0);
      expect(m.estimate(15000), isNull);
      expect(m.blockAt(15000), 0);
      expect(m.blockAt(0), 0);
      expect(map(5000, 29999).noEstimate, NoEstimateReason.veryShort);
    });

    test('under 100 words, whatever the duration, shows the start only', () {
      expect(map(99, 3600000).noEstimate, NoEstimateReason.veryShort);
      expect(map(1, 3600000).blockAt(1800000), 0);
    });

    test('exactly 30 seconds and 100 words is estimated', () {
      expect(map(100, 30000).hasEstimate, isTrue);
      expect(map(100, 30000).wordAt(15000), 50);
    });

    test('no words or no duration are their own reasons', () {
      expect(map(0, 20000).noEstimate, NoEstimateReason.noWords);
      expect(map(500, 0).noEstimate, NoEstimateReason.noDuration);
    });

    test('the plain proportional map does not apply the rule', () {
      final m = PositionMap.proportional(
        chapter: _chapter([10]),
        durationMs: 1000,
      );
      expect(m.hasEstimate, isTrue);
    });

    test('fixture chapter 3 (20 s, 53 words) shows its start', () {
      final manifest = loadEstimateBookManifest();
      final index = estimateBookIndex(manifest);
      final probes = (manifest['probes']! as List<Object?>)
          .cast<Map<String, Object?>>()
          .where((p) => p['expectedWord'] == null);
      expect(probes, isNotEmpty);
      for (final p in probes) {
        final a = estimateBookAudio(manifest, p['audioChapter']! as int);
        final m = PositionMap.withCorrections(
          chapter: index.chapterById(a.textId!)!,
          durationMs: a.durationMs,
        );
        expect(m.noEstimate, NoEstimateReason.veryShort);
        expect(m.blockAt(p['atMs']! as int), p['expectedBlock']);
        expect(m.wordAt(p['atMs']! as int), 0);
      }
    });
  });

  group('the whole-book estimate', () {
    // Front matter (1 block, 30 words), two story chapters, back matter.
    final index = WordIndex(
      converterVersion: 1,
      chapters: [
        _chapter([30], matter: MatterPlacement.front, id: 'front'),
        _chapter([10, 0, 10, 20], id: 'one'),
        _chapter([40, 20], id: 'two'),
        _chapter([15], matter: MatterPlacement.back, id: 'back'),
      ],
    );
    const hours = 3600000;

    test('bodyWords and the body-word lookup skip matter chapters', () {
      expect(index.bodyWords, 100);
      expect(index.locateBodyWord(1), (chapter: 1, block: 0));
      expect(index.locateBodyWord(10), (chapter: 1, block: 0));
      expect(index.locateBodyWord(11), (chapter: 1, block: 2));
      expect(index.locateBodyWord(40), (chapter: 1, block: 3));
      expect(index.locateBodyWord(41), (chapter: 2, block: 0));
      expect(index.locateBodyWord(100), (chapter: 2, block: 1));
      expect(index.locateBodyWord(0), isNull);
      expect(index.locateBodyWord(101), isNull);
    });

    test('every body word locates to a block holding it', () {
      for (var w = 1; w <= 100; w++) {
        final at = index.locateBodyWord(w)!;
        final chapter = index.chapters[at.chapter];
        expect(chapter.matter, MatterPlacement.body);
        expect(chapter.wordsInBlock(at.block), greaterThan(0));
      }
    });

    test('a position in the whole audio maps over the body words', () {
      final e = buildChapterEstimate(
        index: index,
        origin: AudioChapterOrigin.wholeBook,
        durationMs: 10 * hours,
        textChapter: null,
        wholeBook: true,
      );
      expect(e.kind, EstimateKind.wholeBook);
      expect(e.at(0)!.chapter, 1);
      expect(e.at(0)!.block, 0);
      // Halfway through the audio is body word 50: chapter 2, block 0.
      expect(e.at(5 * hours)!.word, 50);
      expect(e.at(5 * hours)!.chapter, 2);
      expect(e.at(5 * hours)!.block, 0);
      expect(e.at(10 * hours)!.chapter, 2);
      expect(e.at(10 * hours)!.block, 1);
      // Never a matter chapter, front or back.
      for (var ms = 0; ms <= 10 * hours; ms += 99999) {
        final at = e.at(ms)!;
        expect(index.chapters[at.chapter].matter, MatterPlacement.body);
      }
    });

    test('the inverse maps a block back to a moment inside it', () {
      final e = buildChapterEstimate(
        index: index,
        origin: AudioChapterOrigin.wholeBook,
        durationMs: 10 * hours,
        textChapter: null,
        wholeBook: true,
      );
      for (final (c, b) in [(1, 0), (1, 2), (1, 3), (2, 0), (2, 1)]) {
        final ms = e.msOfBlock(c, b);
        final at = e.at(ms)!;
        expect((at.chapter, at.block), (c, b), reason: 'chapter $c block $b');
      }
      expect(e.msOfBlock(0, 0), 0); // front matter: where the body starts
      expect(e.msOfBlock(3, 0), 10 * hours); // back matter: the end
      expect(e.msOfBlock(9, 0), -1);
    });

    test(
      'a correction point makes the whole-book estimate pass through it',
      () {
        // Far off: the narrator is at body word 80 (chapter 2, block 1: first
        // word 61 is block 1) at 2 hours.
        final plain = buildChapterEstimate(
          index: index,
          origin: AudioChapterOrigin.wholeBook,
          durationMs: 10 * hours,
          textChapter: null,
          wholeBook: true,
        );
        final word = plain.firstWordOfBlock(2, 1);
        expect(word, 81);
        final e = buildChapterEstimate(
          index: index,
          origin: AudioChapterOrigin.wholeBook,
          durationMs: 10 * hours,
          textChapter: null,
          wholeBook: true,
          points: [_p(2 * hours, word)],
        );
        expect(e.kind, EstimateKind.wholeBook);
        expect(e.points, 1);
        expect(e.at(2 * hours)!.chapter, 2);
        expect(e.at(2 * hours)!.block, 1);
        expect(e.at(2 * hours)!.word, 81);
        expect(plain.at(2 * hours)!.chapter, 1);
      },
    );

    test('off: no estimate, no marker, with the reason', () {
      final e = buildChapterEstimate(
        index: index,
        origin: AudioChapterOrigin.wholeBook,
        durationMs: 10 * hours,
        textChapter: null,
        points: [_p(2 * hours, 81)],
      );
      expect(e.kind, EstimateKind.none);
      expect(e.reason, NoEstimateReason.wholeBookOff);
      expect(e.hasEstimate, isFalse);
      expect(e.at(hours), isNull);
    });

    test('the switch is ignored for a book that has chapters', () {
      final e = buildChapterEstimate(
        index: index,
        origin: AudioChapterOrigin.metadata,
        durationMs: 10 * hours,
        textChapter: null,
        wholeBook: true,
      );
      expect(e.kind, EstimateKind.none);
      expect(e.reason, NoEstimateReason.unmatched);
    });
  });

  group('the chapter estimate', () {
    final index = WordIndex(
      converterVersion: 1,
      chapters: [
        _chapter([for (var i = 0; i < 100; i++) 10], id: 'a'),
        _chapter([20], id: 'short'),
      ],
    );

    ChapterEstimate build({
      int? text = 0,
      int ms = _forty,
      List<TextCorrectionPoint> points = const [],
    }) => buildChapterEstimate(
      index: index,
      origin: AudioChapterOrigin.metadata,
      durationMs: ms,
      textChapter: text,
      points: points,
    );

    test('proportional, corrected, start only, none', () {
      expect(build().kind, EstimateKind.proportional);
      final corrected = build(points: [_p(20 * _minute, 341)]);
      expect(corrected.kind, EstimateKind.corrected);
      expect(corrected.at(20 * _minute)!.block, 34);
      expect(corrected.at(20 * _minute)!.chapter, 0);
      expect(build(text: 1).kind, EstimateKind.startOnly);
      expect(build(text: 1).at(10000), isNull);
      expect(build(text: 1).msOfBlock(1, 0), 0);
      expect(build(text: null).reason, NoEstimateReason.unmatched);
      expect(build(text: 7).reason, NoEstimateReason.unmatched);
      expect(
        buildChapterEstimate(
          index: null,
          origin: AudioChapterOrigin.metadata,
          durationMs: 1,
          textChapter: 0,
        ).reason,
        NoEstimateReason.noIndex,
      );
      expect(build(ms: 0).reason, NoEstimateReason.noDuration);
    });

    test(
      'the inverse goes through the points and only for the matched chapter',
      () {
        final e = build(points: [_p(20 * _minute, 341)]);
        final ms = e.msOfBlock(0, 34);
        expect(e.at(ms)!.block, 34);
        expect(e.msOfBlock(1, 0), -1);
        expect(e.firstWordOfBlock(0, 34), 341);
        expect(e.firstWordOfBlock(1, 0), -1);
      },
    );
  });

  group('the switch and the source over the database', () {
    late CompanionBackupDevice device;
    setUp(() async {
      device = CompanionBackupDevice();
      await device.book('x');
      await device.link('x');
    });
    tearDown(() => device.close());

    final index = WordIndex(
      converterVersion: 1,
      chapters: [
        _chapter([for (var i = 0; i < 100; i++) 10]),
      ],
    );

    test('off by default, on and off again, kept across a restart', () async {
      final store = WholeBookEstimateStore(device.db);
      expect(await store.isOn('x'), isFalse);
      expect(await store.set('x', on: true), isTrue);
      expect(await store.isOn('x'), isTrue);
      final reopened = device.reopenDatabase();
      addTearDown(reopened.close);
      expect(await WholeBookEstimateStore(reopened).isOn('x'), isTrue);
      expect(await store.set('x', on: false), isTrue);
      expect(await store.isOn('x'), isFalse);
    });

    test('a book without a linked text has no switch', () async {
      final store = WholeBookEstimateStore(device.db);
      expect(await store.set('nope', on: true), isFalse);
      expect(await store.isOn('nope'), isFalse);
    });

    test('the switch survives unlink with Keep file and a relink', () async {
      final store = WholeBookEstimateStore(device.db);
      await store.set('x', on: true);
      await device.service.unlink('x', choice: UnlinkChoice.keepFile);
      expect(await store.isOn('x'), isFalse);
      final text = (await device.service.unlinkedTexts()).single;
      await device.service.linkUnlinkedText(text.id, bookId: 'x');
      expect(await store.isOn('x'), isTrue);
    });

    test('watch emits the value and each change', () async {
      final store = WholeBookEstimateStore(device.db);
      final seen = <bool>[];
      final sub = store.watch('x').listen(seen.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      await store.set('x', on: true);
      await pumpEventQueue();
      await store.set('x', on: false);
      await pumpEventQueue();
      expect(seen, [false, true, false]);
    });

    test('turning it off keeps the points; turning it on uses them', () async {
      final points = CorrectionPointStore(device.db);
      final flag = WholeBookEstimateStore(device.db);
      final source = ChapterEstimateSource(device.db);
      final body = BodyWordSpace(index);
      await flag.set('x', on: true);
      final out = await points.add(
        bookId: 'x',
        audioChapter: 0,
        audioMs: 20 * _minute,
        word: 341,
        chapter: body,
        durationMs: _forty,
      );
      expect(out.status, CorrectionStatus.stored);
      Future<ChapterEstimate> read() => source.estimate(
        bookId: 'x',
        audioChapter: 0,
        index: index,
        origin: AudioChapterOrigin.wholeBook,
        durationMs: _forty,
        textChapter: null,
      );
      final on = await read();
      expect(on.kind, EstimateKind.wholeBook);
      expect(on.at(20 * _minute)!.block, 34);
      await flag.set('x', on: false);
      expect((await read()).kind, EstimateKind.none);
      expect(await points.pointsFor('x', 0), hasLength(1));
      await flag.set('x', on: true);
      expect((await read()).at(20 * _minute)!.block, 34);
    });

    test('watch rebuilds the estimate when a point is added', () async {
      final points = CorrectionPointStore(device.db);
      final source = ChapterEstimateSource(device.db);
      final kinds = <EstimateKind>[];
      final sub = source
          .watch(
            bookId: 'x',
            audioChapter: 2,
            index: index,
            origin: AudioChapterOrigin.metadata,
            durationMs: _forty,
            textChapter: 0,
          )
          .listen((e) => kinds.add(e.kind));
      addTearDown(sub.cancel);
      await pumpEventQueue();
      await points.add(
        bookId: 'x',
        audioChapter: 2,
        audioMs: 20 * _minute,
        word: 341,
        chapter: index.chapters[0],
        durationMs: _forty,
      );
      await pumpEventQueue();
      expect(kinds.first, EstimateKind.proportional);
      expect(kinds.last, EstimateKind.corrected);
    });
  });
}
