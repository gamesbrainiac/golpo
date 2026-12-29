@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/chapter_matching_fixtures.dart';

/// Titles `prefix 1` to `prefix n`.
List<String> numbered(int n, {String prefix = 'Chapter'}) => [
  for (var i = 1; i <= n; i++) '$prefix $i',
];

/// The text chapter each audio chapter is matched to (null when unmatched).
List<int?> mapping(ChapterAlignment a) => [
  for (var i = 0; i < a.audioCount; i++) a.textFor(i),
];

ScoredTitle prepared(String title, {int index = 1, int count = 10}) {
  final n = normaliseChapterTitle(title);
  return ScoredTitle(n, classifyMatter(n, index: index, count: count));
}

double score(String audio, String text) =>
    scorePair(prepared(audio), prepared(text)).score;

void main() {
  group('golden fixtures', () {
    for (final name in chapterMatchingFixtureNames()) {
      final fixture = loadChapterMatchingFixture(name);
      final expected = fixture['expected'];
      if (fixture['audio'] is! List ||
          fixture['text'] is! List ||
          expected is! Map ||
          expected['pairs'] is! List ||
          expected['summary'] is! Map) {
        continue;
      }
      final audio = (fixture['audio']! as List).cast<Map<String, Object?>>();
      final text = (fixture['text']! as List).cast<Map<String, Object?>>();
      final pairs = (expected['pairs']! as List).cast<Map<String, Object?>>();
      final summary = (expected['summary']! as Map).cast<String, Object?>();
      final wholeBook =
          audio.length == 1 && audio.first['source'] == 'single-file';

      test(name, () {
        final result = alignChapters(
          [for (final a in audio) a['title']! as String],
          [for (final t in text) t['title']! as String],
          singleFileWithoutChapters: wholeBook,
        );
        // Fixture `index` values are ids; the result uses list positions.
        final audioPos = {
          for (var i = 0; i < audio.length; i++) audio[i]['index']! as int: i,
        };
        final textPos = {
          for (var j = 0; j < text.length; j++) text[j]['index']! as int: j,
        };
        for (final p in pairs) {
          final a = audioPos[p['audio']]!;
          final want = p['text'] == null ? null : textPos[p['text']]!;
          expect(result.textFor(a), want, reason: 'audio ${p['audio']}');
          final pair = result.pairFor(a);
          expect(
            pair == null ? null : (pair.uncertain ? 'uncertain' : 'confident'),
            p['confidence'],
            reason: 'audio ${p['audio']} confidence',
          );
        }
        if (expected['unmatchedText'] is List) {
          expect(result.unmatchedText, [
            for (final i in (expected['unmatchedText']! as List))
              textPos[i as int]!,
          ]);
        }
        expect(result.summary.matched, summary['matched']);
        expect(result.summary.total, summary['total']);
        expect(result.summary.toCheck, summary['toCheck']);
        expect(result.summary.orderOnly, summary['orderOnly']);
        expect(result.summary.text, summary['text']);
      });
    }

    test('single file without chapters matches nothing', () {
      final fixture = loadChapterMatchingFixture('single-file-no-chapters');
      final text = (fixture['text']! as List).cast<Map<String, Object?>>();
      final result = alignChapters(
        ['whole-book.m4b'],
        [for (final t in text) t['title']! as String],
        singleFileWithoutChapters: true,
      );
      expect(result.pairs, isEmpty);
      expect(result.noChapters, isTrue);
    });

    test('numbering-styles cases', () {
      final fixture = loadChapterMatchingFixture('numbering-styles');
      for (final c
          in (fixture['cases']! as List).cast<Map<String, Object?>>()) {
        if (c['required'] != true) continue;
        final result = alignChapters(
          [c['audio']! as String],
          [c['text']! as String],
        );
        expect(
          result.pairs.length == 1,
          c['match'],
          reason: '${c['audio']} vs ${c['text']}',
        );
      }
    });

    test('generated 500 by 500 matches every chapter well inside a second', () {
      const roman = <(int, String)>[
        (1000, 'M'),
        (900, 'CM'),
        (500, 'D'),
        (400, 'CD'),
        (100, 'C'),
        (90, 'XC'),
        (50, 'L'),
        (40, 'XL'),
        (10, 'X'),
        (9, 'IX'),
        (5, 'V'),
        (4, 'IV'),
        (1, 'I'),
      ];
      String toRoman(int n) {
        final b = StringBuffer();
        var r = n;
        for (final (v, s) in roman) {
          while (r >= v) {
            b.write(s);
            r -= v;
          }
        }
        return b.toString();
      }

      final audio = numbered(500);
      final text = [for (var i = 1; i <= 500; i++) 'CHAPTER ${toRoman(i)}.'];
      final watch = Stopwatch()..start();
      final result = alignChapters(audio, text);
      watch.stop();
      expect(result.summary.matched, 500);
      expect(result.summary.toCheck, 0);
      // Generous: the formal budget (1 s) is task 3.5's test.
      expect(watch.elapsedMilliseconds, lessThan(budgetOf(5000)));
    });
  });

  group('stave, canto and name containment (TXT-327)', () {
    test('stave and canto number chapters like "chapter"', () {
      expect(score('Stave 1 - Marley', 'STAVE ONE: MARLEY'), kExactTitleScore);
      expect(score('Stave 2', 'Chapter 2'), kExactTitleScore);
      expect(score('Canto IV', 'Canto 4: Limbo'), kOrdinalAgreeScore);
      expect(score('Stave 2', 'Stave 3'), 0);
      expect(score('Stave', 'Stave Rack'), isNot(kExactTitleScore));
    });

    test('a shorter name inside a longer one is confident', () {
      final s = score(
        'The Blue Carbuncle',
        'VII. THE ADVENTURE OF THE BLUE CARBUNCLE',
      );
      expect(s, kNameContainedScore);
      expect(s, greaterThanOrEqualTo(kUncertainBelow));
      expect(s, lessThan(kOrdinalAgreeScore));
    });

    test('containment never beats equal titles or contradicts numbers', () {
      expect(
        score('The Blue Carbuncle', 'The Blue Carbuncle'),
        kExactTitleScore,
      );
      expect(score('Chapter 3: The Garden', 'Chapter 5: The Garden Party'), 0);
      expect(
        score(
          'Chapter 3: Blue Carbuncle',
          'Chapter 3: Adventure of Blue Carbuncle',
        ),
        kOrdinalAgreeScore,
      );
    });

    test('one shared word, partial overlap and reordering stay uncertain', () {
      final one = score('The Garden', 'The Garden Party at Night');
      expect(one, kNameContainedOneWordScore);
      expect(one, lessThan(kUncertainBelow));
      expect(
        score('The Blue Door', 'The Blue Carbuncle Affair'),
        lessThan(kUncertainBelow),
      );
      expect(score('Snow in April', 'April Snow'), lessThan(kUncertainBelow));
      expect(score('The Of', 'The Garden'), 0);
    });
  });

  group('chapter ranges start at their first number (TXT-327)', () {
    test('forms that are ranges', () {
      for (final t in [
        'Chapters 4-5',
        'Chapters 4 to 5',
        'Chapters 4 & 5',
        'Chapter 4-5',
        'Chapters IV-V',
        'Chapters 4 \u2013 5: The Storm',
      ]) {
        final o = normaliseChapterTitle(t).ordinals;
        expect(o, hasLength(1), reason: t);
        expect(o.single.value, 4, reason: t);
        expect(o.single.rangeEnd, 5, reason: t);
        expect(score(t, 'Chapter IV'), kRangeStartScore, reason: t);
        expect(score(t, 'Chapter 5'), 0, reason: t);
      }
    });

    test('forms that are not ranges', () {
      for (final t in [
        'Part 1 - Chapter 2',
        'Chapter 4 - 5 Ways to Fail',
        'Chapter one and two',
        'Chapter 5-4',
        'Chapter 5-5',
        '1914-1918',
        'Chapter 4: 1914-1918',
        'Chapter 4, 5',
      ]) {
        final o = normaliseChapterTitle(t).ordinals;
        expect(o.where((x) => x.rangeEnd != null), isEmpty, reason: t);
      }
      expect(
        normaliseChapterTitle('Part 1 - Chapter 2').ordinals,
        hasLength(2),
      );
    });

    test('a range title never equals a single chapter title', () {
      expect(score('Chapters 4-5', 'Chapter 4'), lessThan(kUncertainBelow));
      expect(score('Chapters 4-5', 'Chapters 4-5'), kExactTitleScore);
    });

    test('grouped audio matches the first chapter of each group', () {
      final r = alignChapters(
        ['Chapters 1-3', 'Chapters 4-5'],
        [for (var i = 1; i <= 6; i++) 'Chapter $i'],
      );
      expect(mapping(r), [0, 3]);
      expect(r.pairs.every((p) => p.uncertain), isTrue);
    });
  });

  group('scoring terms', () {
    test('exact normalised title scores 1.0', () {
      expect(score('Chapter 3', 'CHAPTER III.'), kExactTitleScore);
    });

    test('equal ordinal across styles scores 0.9', () {
      expect(score('Chapter Twelve', 'XII. The Storm'), kOrdinalAgreeScore);
      expect(score('Book III', 'Book 3: The Return'), kOrdinalAgreeScore);
    });

    test(
      'equal ordinals with disjoint names are lowered but stay confident',
      () {
        final s = score('Chapter 5: The Storm', 'Chapter 5: The Garden');
        expect(s, closeTo(kOrdinalAgreeScore - kNameDisagreePenalty, 1e-9));
        expect(s, greaterThanOrEqualTo(kUncertainBelow));
      },
    );

    test('conflicting numbers are strong evidence against', () {
      final p = scorePair(prepared('Chapter 11'), prepared('XII. The Storm'));
      expect(p.score, 0);
      expect(p.evidence, PairEvidence.conflict);
      expect(p.allowed, isFalse);
    });

    test('a part heading does not match a part-and-chapter title', () {
      expect(score('Part 1, Chapter 1', 'PART I'), 0);
      expect(score('Part 1, Chapter 1', 'Chapter 1'), kOrdinalAgreeScore);
      expect(score('Part 2, Chapter 1', 'Part 1, Chapter 1'), 0);
    });

    test('kinds must agree unless a number is bare', () {
      expect(score('Chapter 3', 'Part 3'), 0);
      expect(score('Chapter 3', '3. Storm'), kOrdinalAgreeScore);
    });

    test(
      'same names, different numbers (renumbered) score below uncertain',
      () {
        final s = score('Chapter 3: The Storm', 'Chapter 4: The Storm');
        expect(s, kRenumberedScore);
        expect(s, lessThan(kUncertainBelow));
      },
    );

    test(
      'names without numbers: equal 1.0, overlap scaled Jaccard, disjoint 0',
      () {
        expect(score('The Lamp', 'THE LAMP'), kExactTitleScore);
        expect(score('01 - The Lamp', 'The Lamp'), kExactTitleScore);
        expect(
          score('Snow in April', 'April Snow'),
          closeTo(kNameJaccardWeight * 2 / 3, 1e-9),
        );
        expect(score('The Lamp', 'A Quiet Wedding'), 0);
      },
    );

    test('a missing name or number gives the neutral score', () {
      expect(score('Chapter 5', 'The Garden'), kNeutralScore);
      expect(score('Track 01', 'The Arrival'), kNeutralScore);
      expect(kNeutralScore, lessThanOrEqualTo(kOrderOnlyCeiling));
    });

    test('matter only pairs with matter of the same kind', () {
      expect(score('Preface', 'Preface'), kExactTitleScore);
      expect(score('Preface', 'Chapter 1'), 0);
      expect(score('Opening credits', 'Title page'), 0);
      expect(
        score('Introduction', 'Introduction by the Reader'),
        greaterThanOrEqualTo(kMatterKindScore),
      );
    });

    test('a preface the classifier misses still pairs weakly', () {
      final s = score('Preface', 'Preface to the Second Edition');
      expect(s, kMatterPrefixScore);
      expect(s, lessThan(kUncertainBelow));
      // The classifier calls it body, so a numbered chapter is only neutral.
      expect(
        score('Chapter 1', 'Preface to the Second Edition'),
        kNeutralScore,
      );
    });
  });

  group('gaps', () {
    test('extra front matter on the text side', () {
      final r = alignChapters(numbered(5), [
        'Title page',
        'Contents',
        ...numbered(5),
      ]);
      expect(mapping(r), [2, 3, 4, 5, 6]);
      expect(r.summary.toCheck, 0);
    });

    test('extra front matter on the audio side', () {
      final r = alignChapters(['Opening credits', ...numbered(5)], numbered(5));
      expect(mapping(r), [null, 0, 1, 2, 3, 4]);
      expect(r.summary.text, '5 of 6 audio chapters matched');
    });

    test('missing chapters in the middle stay unmatched on the right side', () {
      final audio = numbered(8);
      final text = [
        for (final i in [1, 2, 3, 6, 7, 8]) 'Chapter $i',
      ];
      final r = alignChapters(audio, text);
      expect(mapping(r), [0, 1, 2, null, null, 3, 4, 5]);
      expect(r.summary.toCheck, 0);
    });

    test('a text chapter without audio stays unmatched', () {
      final audio = [
        for (final i in [1, 2, 4, 5]) 'Chapter $i',
      ];
      final r = alignChapters(audio, numbered(5));
      expect(mapping(r), [0, 1, 3, 4]);
      expect(r.unmatchedText, [2]);
    });

    test('extra back matter on either side', () {
      final r1 = alignChapters(
        [...numbered(4), 'End credits'],
        [...numbered(4), 'Appendix', 'Index'],
      );
      expect(mapping(r1), [0, 1, 2, 3, null]);
      final r2 = alignChapters(numbered(4), [
        ...numbered(4),
        'Project Gutenberg licence',
      ]);
      expect(mapping(r2), [0, 1, 2, 3]);
      expect(r2.unmatchedText, [4]);
    });
  });

  group('structure', () {
    test('parts and chapters: repeated chapter numbers follow the order', () {
      final audio = [
        for (final p in [1, 2])
          for (final c in [1, 2, 3]) 'Part $p, Chapter $c',
      ];
      final text = [
        'PART I',
        'Chapter 1',
        'Chapter 2',
        'Chapter 3',
        'PART II',
        'Chapter 1',
        'Chapter 2',
        'Chapter 3',
      ];
      final r = alignChapters(audio, text);
      expect(mapping(r), [1, 2, 3, 5, 6, 7]);
      expect(r.unmatchedText, [0, 4]);
      expect(r.summary.toCheck, 0);
    });

    test('duplicate titles across parts never cross', () {
      final r = alignChapters(
        ['Chapter 1', 'Chapter 2', 'Chapter 1', 'Chapter 2'],
        ['Chapter 1', 'Chapter 2', 'Chapter 1', 'Chapter 2'],
      );
      expect(mapping(r), [0, 1, 2, 3]);
    });

    test('story collection by titles only', () {
      final r = alignChapters(
        ['01 - The Lamp', '02 - A Quiet Wedding', '03 - Snow in April'],
        ['THE LAMP', 'A Quiet Wedding', 'Snow in April'],
      );
      expect(mapping(r), [0, 1, 2]);
      expect(r.orderOnly, isFalse);
    });

    test('story collection with a story missing from the audio', () {
      final r = alignChapters(
        ['The Lamp', 'Snow in April'],
        ['The Lamp', 'A Quiet Wedding', 'Snow in April'],
      );
      expect(mapping(r), [0, 2]);
    });

    test('renumbered edition: same titles, shifted numbers, flagged', () {
      final r = alignChapters(
        ['Chapter 1: The Lamp', 'Chapter 2: The Storm', 'Chapter 3: The Quay'],
        ['Chapter 2: The Lamp', 'Chapter 3: The Storm', 'Chapter 4: The Quay'],
      );
      expect(mapping(r), [0, 1, 2]);
      expect(r.summary.toCheck, 3);
    });

    test(
      'numbered audio against unnumbered text of equal length is order only',
      () {
        final r = alignChapters(numbered(3), [
          'The Garden',
          'The Well',
          'The Gate',
        ]);
        expect(mapping(r), [0, 1, 2]);
        expect(r.orderOnly, isTrue);
        expect(r.summary.toCheck, 0);
      },
    );
  });

  group('order only', () {
    test('all-untitled lists match by order', () {
      final r = alignChapters(
        ['Track 01', 'Track 02', 'Track 03'],
        ['', '', ''],
      );
      expect(mapping(r), [0, 1, 2]);
      expect(r.orderOnly, isTrue);
    });

    test('unequal counts never use order only', () {
      final r = alignChapters(
        ['Track 01', 'Track 02', 'Track 03'],
        ['The Arrival', 'A Cold Morning', 'Letters Home', 'The Quarry'],
      );
      expect(r.orderOnly, isFalse);
      expect(r.summary.toCheck, r.summary.matched);
    });

    test('contradicting numbers veto order only', () {
      final r = alignChapters(
        ['Chapter 1', 'Chapter 2'],
        ['Chapter 2', 'Chapter 3'],
      );
      expect(r.orderOnly, isFalse);
    });

    test('front matter is left out of the ranks', () {
      final r = alignChapters(
        ['Opening credits', 'Track 01', 'Track 02'],
        ['Title page', 'The Arrival', 'A Cold Morning'],
      );
      expect(mapping(r), [null, 1, 2]);
      expect(r.orderOnly, isTrue);
    });
  });

  group('edges', () {
    test('empty sides', () {
      expect(alignChapters([], []).pairs, isEmpty);
      final a = alignChapters(numbered(3), []);
      expect(a.pairs, isEmpty);
      expect(a.summary.text, '0 of 3 audio chapters matched');
      expect(
        alignChapters([], numbered(3)).summary.text,
        '0 of 0 audio chapters matched',
      );
    });

    test('a single chapter on each side', () {
      expect(mapping(alignChapters(['Chapter 1'], ['CHAPTER I.'])), [0]);
      expect(mapping(alignChapters(['Chapter 1'], ['Chapter 2'])), [null]);
    });

    test('over the limit falls back to uncertain order only', () {
      const n = kMaxAlignChapters + 5;
      final r = alignChapters(numbered(n), numbered(n));
      expect(r.overLimit, isTrue);
      expect(r.orderOnly, isTrue);
      expect(r.pairs.length, kMaxAlignChapters);
      expect(r.pairs.every((p) => p.uncertain), isTrue);
    });

    test('hostile titles do not break matching', () {
      final long = 'Chapter ${'9' * 5000}';
      final r = alignChapters([long, '\u0000', ''], [long, '', '\u202e']);
      expect(r.pairs.length, lessThanOrEqualTo(3));
    }, tags: 'security');

    test('pairs are strictly increasing and one-to-one', () {
      final r = alignChapters(
        ['Chapter 1', 'Chapter 1', 'Chapter 2', 'Preface', 'Chapter 3'],
        ['Preface', 'Chapter 1', 'Chapter 1', 'Chapter 3', 'Chapter 2'],
      );
      for (var k = 1; k < r.pairs.length; k++) {
        expect(r.pairs[k].audio, greaterThan(r.pairs[k - 1].audio));
        expect(r.pairs[k].text, greaterThan(r.pairs[k - 1].text));
      }
    });
  });

  group('determinism', () {
    test('same input twice gives equal results', () {
      final audio = ['Opening credits', ...numbered(10), 'End credits'];
      final text = ['Title page', ...numbered(9), 'Notes'];
      final a = alignChapters(audio, text);
      final b = alignChapters(List.of(audio), List.of(text));
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('ties go to the earlier chapters', () {
      // Three identical text chapters for one audio chapter: the first wins.
      final r = alignChapters(
        ['The Lamp'],
        ['The Lamp', 'The Lamp', 'The Lamp'],
      );
      expect(mapping(r), [0]);
      // And one text chapter for three audio chapters: the first audio wins.
      final s = alignChapters(
        ['The Lamp', 'The Lamp', 'The Lamp'],
        ['The Lamp'],
      );
      expect(mapping(s), [0, null, null]);
    });

    test('result does not depend on how the same lists were built', () {
      final audio = numbered(30);
      final text = [for (var i = 1; i <= 30; i++) 'CHAPTER $i.'];
      final a = alignChapters(audio, text);
      final b = alignChapters([...audio.reversed].reversed.toList(), text);
      expect(a, b);
    });
  });
}
