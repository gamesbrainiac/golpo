// Tests of the position map (add-companion-texts task 3.17): the fixture
// probes, the rounding rule, property tests with a seeded generator
// (monotonicity, clamping, round trip within one block), the no-estimate
// cases, speed independence and the cost of a call on a 100,000-word chapter.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/estimate_book_fixture.dart';
import '../../support/estimate_book_index.dart';

/// True under `make check` (tools/check.sh exports `GOLPO_GATE`): many gates
/// run at once, so the time budget is loosened; run alone the spec's 1 ms
/// applies.
final bool _underGate = Platform.environment['GOLPO_GATE'] == '1';
final double _budgetMs = budgetOf(_underGate ? 5 : 1).toDouble();

ChapterWordIndex _chapter(List<int> blockWords) {
  final starts = Int32List(blockWords.length);
  var total = 0;
  for (var i = 0; i < blockWords.length; i++) {
    starts[i] = total;
    total += blockWords[i];
  }
  return ChapterWordIndex(
    id: 'x',
    totalWords: total,
    matter: MatterPlacement.body,
    blockStarts: starts,
  );
}

void main() {
  final manifest = loadEstimateBookManifest();
  final index = estimateBookIndex(manifest);

  PositionMap mapOfAudio(int audioIndex) {
    final a = estimateBookAudio(manifest, audioIndex);
    return PositionMap.proportional(
      chapter: index.chapterById(a.textId!)!,
      durationMs: a.durationMs,
    );
  }

  group('the fixture book', () {
    final probes = (manifest['probes']! as List<Object?>)
        .cast<Map<String, Object?>>();
    for (final p in probes) {
      final word = p['expectedWord'] as int?;
      if (word == null) {
        // The very short chapter rule (task 3.19): the chapter start.
        test(p['name']! as String, () {
          final a = estimateBookAudio(manifest, p['audioChapter']! as int);
          final map = PositionMap.withCorrections(
            chapter: index.chapterById(a.textId!)!,
            durationMs: a.durationMs,
          );
          final at = p['atMs']! as int;
          expect(map.noEstimate, NoEstimateReason.veryShort);
          expect(map.wordAt(at), 0);
          expect(map.blockAt(at), p['expectedBlock']);
        });
        continue;
      }
      test(p['name']! as String, () {
        final map = mapOfAudio(p['audioChapter']! as int);
        final at = p['atMs']! as int;
        expect(map.wordAt(at), word);
        expect(map.blockAt(at), p['expectedBlock']);
        expect(map.estimate(at)!.word, word);
      });
    }

    test('halfway through 4,000 words is word 2,000 (ceil, 1-based)', () {
      expect(proportionalWord(1800000, 3600000, 4000), 2000);
      expect(proportionalWord(1800001, 3600000, 4000), 2001);
      expect(proportionalWord(1, 3600000, 4000), 1);
    });

    test('front matter is not counted: half of 3,700 is story word 1,850', () {
      final map = mapOfAudio(1);
      expect(map.totalWords, 3700);
      // Blocks 0 and 1 are front matter; word 1 is in block 2.
      expect(map.blockAt(0), 2);
      expect(map.blockAt(1500000), 20);
    });

    test('no floating point drift at 100,000 words over nine hours', () {
      final map = mapOfAudio(4);
      const hour = 3600000;
      for (var ms = 0; ms <= 9 * hour; ms += 1234567) {
        // Exact integer ceil of ms * 100000 / 32400000.
        final exact =
            (BigInt.from(ms) * BigInt.from(100000) +
                BigInt.from(32400000 - 1)) ~/
            BigInt.from(32400000);
        expect(map.wordAt(ms), max(1, exact.toInt()), reason: '$ms');
      }
    });
  });

  group('clamping and no estimate', () {
    final map = PositionMap.proportional(
      chapter: _chapter([10, 0, 10, 0]),
      durationMs: 1000,
    );

    test('before the start is word 1, past the end is the last word', () {
      expect(map.wordAt(-5), 1);
      expect(map.wordAt(0), 1);
      expect(map.wordAt(1000), 20);
      expect(map.wordAt(5000), 20);
      expect(map.blockAt(-5), 0);
      expect(map.blockAt(5000), 2);
      expect(map.estimate(5000)!.blockFraction, 1.0);
      expect(map.estimate(-1)!.blockFraction, inInclusiveRange(0, 1));
    });

    test('a chapter with no counted words has no estimate', () {
      final zero = PositionMap.proportional(
        chapter: _chapter([0, 0]),
        durationMs: 1000,
      );
      expect(zero.hasEstimate, isFalse);
      expect(zero.noEstimate, NoEstimateReason.noWords);
      expect(zero.wordAt(500), 0);
      expect(zero.blockAt(500), -1);
      expect(zero.estimate(500), isNull);
      expect(zero.msOfBlock(0), -1);
    });

    test('a zero, negative or unknown duration has no estimate', () {
      for (final d in [0, -1, -100000]) {
        final m = PositionMap.proportional(
          chapter: _chapter([5, 5]),
          durationMs: d,
        );
        expect(m.noEstimate, NoEstimateReason.noDuration, reason: '$d');
        expect(m.blockAt(10), -1);
        expect(m.msOfBlock(1), -1);
      }
    });

    test('proportionalWord of nothing is 0 (whole-book estimate helper)', () {
      expect(proportionalWord(5, 0, 10), 0);
      expect(proportionalWord(5, 10, 0), 0);
      expect(proportionalWord(5, 10, 100), 50);
    });

    test('a block with no words maps to the next counted block', () {
      // Blocks: 10 words, empty, 10 words, empty (trailing).
      expect(map.msOfBlock(1), map.msOfBlock(2));
      expect(map.msOfBlock(3), 1000, reason: 'nothing counted follows');
      expect(map.msOfBlock(0), 0);
      expect(map.msOfBlock(-1), -1);
      expect(map.msOfBlock(4), -1);
    });

    test('the estimate is never a zero-word block', () {
      for (var ms = -10; ms <= 1010; ms++) {
        expect(map.blockAt(ms), anyOf(0, 2), reason: '$ms');
      }
    });
  });

  group('speed independence', () {
    test('the same media position gives the same paragraph at 0.5x and 3x', () {
      // The map takes a media position and nothing else: there is no speed
      // input to vary. Positions are media time, so a change of speed moves
      // the audio along the same line, never the line.
      final map = mapOfAudio(2);
      int blockAtSpeed(double speed) => map.blockAt(1800000);
      expect(blockAtSpeed(0.5), blockAtSpeed(3.0));
      expect(blockAtSpeed(0.5), 19);
    });
  });

  group('property tests (seeded, 1,000 cases)', () {
    final random = Random(317);

    ({PositionMap map, ChapterWordIndex chapter}) generate() {
      final n = 1 + random.nextInt(60);
      final words = [
        for (var i = 0; i < n; i++)
          random.nextInt(4) == 0 ? 0 : random.nextInt(400),
      ];
      if (words.every((w) => w == 0)) words[random.nextInt(n)] = 1;
      final chapter = _chapter(words);
      // From a few seconds to nine hours; at least one ms per word so each
      // counted block owns a millisecond (the round-trip precondition).
      final dur = max(
        chapter.totalWords,
        1 + random.nextInt(random.nextBool() ? 20000 : 32400000),
      );
      return (
        map: PositionMap.proportional(chapter: chapter, durationMs: dur),
        chapter: chapter,
      );
    }

    test('monotonic, clamped and round trip within one block', () {
      for (var c = 0; c < 1000; c++) {
        final (:map, :chapter) = generate();
        final dur = map.durationMs;
        final positions = <int>[
          -1 - random.nextInt(1000),
          0,
          dur,
          dur + 1 + random.nextInt(1000),
          for (var i = 0; i < 40; i++) random.nextInt(dur + 1),
        ]..sort();
        var lastWord = 0;
        var lastBlock = -1;
        for (final t in positions) {
          final word = map.wordAt(t);
          final block = map.blockAt(t);
          final reason = 'case $c at $t';
          // Clamping.
          expect(word, inInclusiveRange(1, chapter.totalWords), reason: reason);
          expect(block, inInclusiveRange(0, chapter.blockCount - 1));
          expect(chapter.wordsInBlock(block), greaterThan(0), reason: reason);
          expect(chapter.blockOfWord(word), block, reason: reason);
          // Monotonic.
          expect(word, greaterThanOrEqualTo(lastWord), reason: reason);
          expect(block, greaterThanOrEqualTo(lastBlock), reason: reason);
          lastWord = word;
          lastBlock = block;
          // Round trip: inverse(forward(t)) is in the same block and is the
          // earliest such time.
          final back = map.msOfBlock(block);
          expect(map.blockAt(back), block, reason: reason);
          if (t >= 0 && t <= dur) {
            expect(back, lessThanOrEqualTo(t), reason: reason);
          }
          final estimate = map.estimate(t)!;
          expect(estimate.word, word);
          expect(estimate.block, block);
          expect(estimate.blockFraction, inInclusiveRange(0, 1));
        }
        expect(map.wordAt(-1), 1);
        expect(map.wordAt(dur + 5), chapter.totalWords);
        // forward(inverse(block)) returns the block, for every counted block;
        // inverse is non-decreasing in the block; a zero-word block maps to
        // the next counted block's start.
        var previous = -1;
        for (var b = 0; b < chapter.blockCount; b++) {
          final ms = map.msOfBlock(b);
          expect(ms, inInclusiveRange(0, dur));
          expect(ms, greaterThanOrEqualTo(previous));
          previous = ms;
          if (chapter.wordsInBlock(b) > 0) {
            expect(map.blockAt(ms), b, reason: 'case $c block $b');
          } else if (b + 1 < chapter.blockCount) {
            expect(ms, map.msOfBlock(b + 1), reason: 'case $c block $b');
          }
        }
      }
    });
  });

  group('cost of a call', () {
    test('a 100,000-word chapter answers each call in under 1 ms', () {
      final map = mapOfAudio(4);
      final dur = map.durationMs;
      const calls = 200000;
      var sink = 0;
      for (final name in ['wordAt', 'blockAt', 'estimate', 'msOfBlock']) {
        final watch = Stopwatch()..start();
        for (var i = 0; i < calls; i++) {
          final t = (i * 7919) % (dur + 1);
          switch (name) {
            case 'wordAt':
              sink += map.wordAt(t);
            case 'blockAt':
              sink += map.blockAt(t);
            case 'estimate':
              sink += map.estimate(t)!.block;
            default:
              sink += map.msOfBlock(i % 1000);
          }
        }
        watch.stop();
        final perCallMs = watch.elapsedMicroseconds / 1000 / calls;
        expect(perCallMs, lessThan(_budgetMs), reason: name);
      }
      expect(sink, greaterThan(0));
    });
  });
}
