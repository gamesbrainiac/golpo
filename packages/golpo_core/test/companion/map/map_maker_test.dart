// From words heard to a map (MAP-102).
@Timeout(Duration(seconds: 60))
library;

import 'dart:math';

import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../bdd/runner.dart' show findRepoRoot;
import '../../support/map_support.dart';

/// A book of one chapter with [words], and the same words as a narrator says
/// them.
MapBook _book(List<String> words) => MapBook([('One', paragraphs(words))]);

/// The map of [words] heard in one file as long as they take.
MapResult _heard(MapBook book, List<HeardWord> words) =>
    mapOfOneFile(book, words, words.last.endMs + 100);

BookAudioMap _map(MapResult result) {
  expect(result, isA<MapFits>());
  return (result as MapFits).map;
}

/// Every word of the book in [words] is read at the time of its turn, give or
/// take [within].
void _expectTimes(
  BookAudioMap map,
  Iterable<(int, int)> words, {
  int within = mapToleranceMs,
  int file = 0,
}) {
  for (final (word, ms) in words) {
    final time = map.timeOf(word);
    expect(time.state, MapTimeState.read, reason: 'word $word');
    expect(time.file, file, reason: 'word $word');
    expect(time.ms, closeTo(ms, within), reason: 'word $word');
  }
}

void main() {
  final novel = madeWords(6000, 1);

  group('finding the words', () {
    test('every word of a clean reading is at its time', () {
      final book = _book(novel);
      final map = _map(_heard(book, spoken(novel)));
      _expectTimes(map, [
        for (var i = 0; i < novel.length; i++) (i + 1, i * stepMs),
      ]);
      expect(map.soundGaps, isEmpty);
      expect(map.textGaps, isEmpty);
      expect(map.isComplete, isTrue);
    });

    test('slips of the recogniser move nothing far and are no gaps', () {
      final book = _book(novel);
      final result = _heard(book, withSlips(spoken(novel), 8, 2));
      final map = _map(result);
      expect(result.foundWords, greaterThan(5200));
      _expectTimes(map, [
        for (var i = 20; i < novel.length - 20; i += 7) (i + 1, i * stepMs),
      ], within: 3 * stepMs);
      expect(map.soundGaps, isEmpty);
      expect(map.textGaps, isEmpty);
    });

    test('uneven speech stays within 50 ms after thinning', () {
      final random = Random(5);
      var ms = 0;
      final words = <HeardWord>[
        for (final w in novel)
          HeardWord(w, ms += 120 + random.nextInt(900), ms + 100),
      ];
      final map = _map(_heard(_book(novel), words));
      _expectTimes(map, [
        for (final (i, w) in words.indexed) (i + 1, w.startMs),
      ]);
      expect(map.files.single!.pointCount, lessThan(novel.length));
    });

    test('words written together, abbreviations and numbers', () {
      const text =
          'Mr. Hale came to-day at 8:35 P.M. with 1,250 pounds for Dr. Moss '
          'and the schoolmistress of St. Anne said that two men had seen '
          'Chapter 12 in the year 1893 before anyone else went away.';
      const said =
          'mister hale came today at eight thirty five p m with one thousand '
          'two hundred and fifty pounds for doctor moss and the school '
          'mistress of saint anne said that 2 men had seen chapter twelve in '
          'the year eighteen hundred and ninety three before any one else '
          'went away';
      final before = madeWords(200, 3);
      final after = madeWords(200, 4);
      final book = MapBook([
        ('One', [...paragraphs(before), text, ...paragraphs(after)]),
      ]);
      final words = [...before, ...said.split(' '), ...after];
      final map = _map(_heard(book, spoken(words)));
      expect(map.soundGaps, isEmpty);
      expect(map.textGaps, isEmpty);
      int at(String word, [int from = 200]) => words.indexOf(word, from);
      final texts = wordsOf(text);
      for (final (written, heard) in [
        ('Hale', 'hale'),
        ('pounds', 'pounds'),
        ('Dr', 'doctor'),
        ('schoolmistress', 'school'),
        ('two', '2'),
        ('12', 'twelve'),
        ('before', 'before'),
        ('went', 'went'),
      ]) {
        _expectTimes(map, [(201 + texts.indexOf(written), at(heard) * stepMs)]);
      }
    });

    test('a poem with a refrain keeps its verses apart', () {
      final refrain = madeWords(24, 31);
      final words = <String>[
        ...madeWords(150, 32),
        for (var verse = 0; verse < 12; verse++) ...[
          ...madeWords(20, 40 + verse),
          ...refrain,
        ],
        ...madeWords(150, 33),
      ];
      final map = _map(_heard(_book(words), withSlips(spoken(words), 15, 3)));
      _expectTimes(map, [
        for (var i = 10; i < words.length - 10; i += 3) (i + 1, i * stepMs),
      ], within: 3 * stepMs);
      expect(map.textGaps, isEmpty);
      expect(map.soundGaps, isEmpty);
    });

    test('writing without spaces is followed by characters', () {
      final random = Random(9);
      final text = [
        for (var i = 0; i < 900; i++)
          String.fromCharCode(0x4e00 + random.nextInt(600)),
      ];
      final book = MapBook([
        (
          '一',
          [for (var p = 0; p < 900; p += 60) text.sublist(p, p + 60).join()],
        ),
      ]);
      // The recogniser gives three characters at a time.
      final words = [
        for (var i = 0; i < 900; i += 3)
          HeardWord(text.sublist(i, i + 3).join(), i * 200, i * 200 + 600),
      ];
      final map = _map(_heard(book, words));
      _expectTimes(map, [for (var i = 0; i < 900; i++) (i + 1, i * 200)]);
    });

    test('times that go back or leave the piece do no harm', () {
      final book = _book(novel.sublist(0, 400));
      final words = spoken(novel.sublist(0, 400));
      final random = Random(8);
      final wild = [
        for (final w in words)
          random.nextInt(5) == 0
              ? HeardWord(w.text, random.nextInt(400000) - 90000, -1)
              : w,
      ];
      expect(_heard(book, [...wild, words.last]), isA<MapFits>());
      // All at one moment.
      final still = [for (final w in words) HeardWord(w.text, 5, 5)];
      expect(mapOfOneFile(book, still, 50), isA<MapFits>());
    });
  });

  group('gaps', () {
    test('random passages missing from the text, and foreign ones in it', () {
      final random = Random(17);
      for (var round = 0; round < 60; round++) {
        final length = const [12, 20, 50, 200, 800][round % 5];
        final at = 300 + random.nextInt(novel.length - length - 600);
        final cut = round.isEven;
        final text = [
          ...novel.sublist(0, at),
          if (!cut) ...madeWords(length, 100 + round),
          ...novel.sublist(cut ? at + length : at),
        ];
        final map = _map(
          _heard(_book(text), withSlips(spoken(novel), 25, round)),
        );
        final why = 'round $round, $length words at $at';
        if (cut) {
          expect(map.textGaps, isEmpty, reason: why);
          final gap = map.soundGaps.single;
          expect(gap.fromMs, closeTo(at * stepMs, 4 * stepMs), reason: why);
          expect(
            gap.toMs,
            closeTo((at + length) * stepMs, 4 * stepMs),
            reason: why,
          );
          // Nothing is marked there, and following goes on after it.
          final place = map.placeAt(0, (at + length ~/ 2) * stepMs);
          expect(place.state, MapState.notInText);
          expect(place.untilMs, gap.toMs);
          expect(map.placeAt(0, gap.toMs).state, MapState.read);
        } else {
          expect(map.soundGaps, isEmpty, reason: why);
          final gap = map.textGaps.single;
          expect(gap.words.first, closeTo(at + 1, 4), reason: why);
          expect(gap.words.last, closeTo(at + length, 4), reason: why);
          expect(gap.ms, closeTo(at * stepMs, 4 * stepMs), reason: why);
        }
      }
    });

    test('7 words are no gap, 8 are one', () {
      for (final (length, gaps) in [(7, 0), (8, 1)]) {
        final extra = madeWords(length, 71);
        final more = [
          ...novel.sublist(0, 500),
          ...extra,
          ...novel.sublist(500, 1000),
        ];
        final sound = _map(_heard(_book(novel.sublist(0, 1000)), spoken(more)));
        expect(sound.soundGaps, hasLength(gaps), reason: '$length heard');
        final text = _map(_heard(_book(more), spoken(novel.sublist(0, 1000))));
        expect(text.textGaps, hasLength(gaps), reason: '$length written');
      }
    });

    test('a passage read twice is followed once', () {
      for (final length in [30, 400, 2500]) {
        final words = [
          ...novel.sublist(0, 1000 + length),
          ...novel.sublist(1000),
        ];
        final map = _map(_heard(_book(novel), spoken(words)));
        final gap = map.soundGaps.single;
        expect(gap.toMs - gap.fromMs, closeTo(length * stepMs, 2 * stepMs));
        expect(map.textGaps, isEmpty);
        _expectTimes(map, [
          (900, 899 * stepMs),
          (5000, (4999 + length) * stepMs),
        ]);
      }
    });

    test('a passage that was spoken and not understood is no gap', () {
      final words = spoken(novel);
      final map = _map(
        _heard(_book(novel), [
          ...words.sublist(0, 2000),
          for (var i = 2000; i < 2040; i += 2)
            HeardWord('mumble', words[i].startMs, words[i + 1].endMs),
          ...words.sublist(2040),
        ]),
      );
      expect(map.soundGaps, isEmpty);
      expect(map.textGaps, isEmpty);
      _expectTimes(map, [(2021, 2020 * stepMs)], within: 4 * stepMs);
    });

    test('front matter and footnotes that are not read', () {
      final story = madeWords(3000, 21);
      final notes = [for (var n = 0; n < 6; n++) madeWords(30, 200 + n)];
      final book = MapBook([
        ('Contents', paragraphs(madeWords(200, 22))),
        (
          'One',
          [
            for (var p = 0; p < 30; p++) ...[
              paragraphs(story.sublist(p * 50, p * 50 + 50)).single,
              if (p % 5 == 4) notes[p ~/ 5].join(' '),
            ],
          ],
        ),
        ('Two', paragraphs(story.sublist(1500))),
        ('Index', paragraphs(madeWords(2500, 23))),
      ]);
      final map = _map(_heard(book, withSlips(spoken(story), 30, 4)));
      final gaps = map.textGaps;
      expect(gaps, hasLength(8));
      expect(gaps.first.words, (first: 1, last: 200));
      expect(gaps.first.ms, 0);
      expect(map.soundGaps, isEmpty);
      expect(map.timeOf(book.words.length).state, MapTimeState.notRead);
    });

    test('a foreword that is read is followed too', () {
      final foreword = madeWords(300, 24);
      final story = madeWords(2000, 25);
      final book = MapBook([
        ('Foreword', paragraphs(foreword)),
        ('One', paragraphs(story)),
      ]);
      expect(book.index.bodyWords, 2000);
      final map = _map(_heard(book, spoken([...foreword, ...story])));
      _expectTimes(map, [(10, 9 * stepMs), (1000, 999 * stepMs)]);
      expect(book.space.locateWord(301), (chapter: 1, block: 0));
    });
  });

  group('files', () {
    /// Words [cuts] apart as files, each with an announcement.
    (List<int>, List<HeardPiece>) files(List<int> cuts) {
      final durations = <int>[];
      final pieces = <HeardPiece>[];
      for (var f = 0; f + 1 < cuts.length; f++) {
        final words = spoken([
          ...madeWords(20, 900 + f),
          ...novel.sublist(cuts[f], cuts[f + 1]),
        ]);
        durations.add(words.last.endMs + 500);
        pieces.add(wholeFile(words, durations.last, file: f));
      }
      return (durations, pieces);
    }

    test('chapters that end elsewhere than the files', () {
      final book = MapBook([
        for (var c = 0; c < 4; c++)
          ('${c + 1}', paragraphs(novel.sublist(c * 1500, c * 1500 + 1500))),
      ]);
      const cuts = [0, 700, 2600, 2950, 6000];
      final (durations, pieces) = files(cuts);
      final maker = MapMaker(text: book.text, fileDurationsMs: durations);
      pieces.forEach(maker.add);
      final map = _map(maker.result());
      for (var f = 0; f < 4; f++) {
        _expectTimes(map, [
          for (var i = cuts[f]; i < cuts[f + 1]; i += 5)
            (i + 1, (20 + i - cuts[f]) * stepMs),
        ], file: f);
        expect(map.placeAt(f, 2000).state, MapState.notInText);
      }
      expect(map.textGaps, isEmpty);
    });

    test('a file that is there twice, and one that is not the book', () {
      final (durations, pieces) = files([0, 6000]);
      final book = _book(novel);
      final credits = spoken(madeWords(90, 77));
      final maker =
          MapMaker(
              text: book.text,
              fileDurationsMs: [
                durations.single,
                durations.single,
                credits.last.endMs,
              ],
            )
            ..add(pieces.single)
            ..add(wholeFile(pieces.single.words, durations.single, file: 1))
            ..add(wholeFile(credits, credits.last.endMs, file: 2));
      final map = _map(maker.result());
      var read = 0;
      for (var i = 1; i <= 6000; i++) {
        if (map.timeOf(i).state == MapTimeState.read) read++;
      }
      expect(read, 6000);
      expect(map.files[2]!.stateOf(0), MapState.notInText);
    });
  });

  group('refused', () {
    void expectRefused(MapResult result, MapRefusal why) {
      expect(result, isA<MapRefused>());
      expect((result as MapRefused).reason, why);
    }

    test('the text of another book, in the same words', () {
      final other = _book(madeWords(6000, 2));
      expectRefused(_heard(other, spoken(novel)), MapRefusal.otherText);
    });

    test('a real chapter against an unrelated one', () {
      final chapter = RealChapter.fixture(findRepoRoot().path);
      expectRefused(
        mapOfOneFile(_book(novel), chapter.heard, chapter.durationMs),
        MapRefusal.otherText,
      );
    });

    test('under 60 % of the words, and not over it', () {
      final book = _book(novel);
      expectRefused(
        _heard(book, spoken(novel.sublist(0, 3500))),
        MapRefusal.textMuchLonger,
      );
      expect(_heard(book, spoken(novel.sublist(0, 3700))), isA<MapFits>());
    });

    test('no words on one side', () {
      expectRefused(
        mapOfOneFile(_book(novel), const [], 1000),
        MapRefusal.nothingHeard,
      );
      expectRefused(
        _heard(MapBook([('One', const [])]), spoken(novel)),
        MapRefusal.emptyText,
      );
    });
  });

  group('while the words arrive', () {
    final book = _book(novel);
    final words = withSlips(spoken(novel), 12, 6);
    const end = 6000 * stepMs;

    HeardPiece piece(int fromMs, int toMs) => HeardPiece(
      file: 0,
      fromMs: fromMs,
      toMs: toMs,
      words: [
        for (final w in words)
          if (w.startMs >= fromMs && w.startMs < toMs) w,
      ],
    );

    test('from the middle on, and what was sure stays', () {
      final maker = MapMaker(text: book.text, fileDurationsMs: [end]);
      const minute = 60000;
      const start = 2500 * stepMs;
      final random = Random(3);
      final sure = <int, MapPlace>{};
      BookAudioMap? map;
      // To the end, then from the beginning to where it started.
      for (final (from, to) in [(start, end), (0, start)]) {
        for (var at = from; at < to; at += minute) {
          final until = min(to, at + minute);
          maker.add(piece(at, until));
          final result = maker.result();
          if (at == from && from == start) {
            expect(result, isA<MapFits>(), reason: 'after one minute');
          }
          if (result is! MapFits) continue;
          map = result.map;
          for (final MapEntry(:key, :value) in sure.entries) {
            expect(map.placeAt(0, key), value, reason: 'at $key');
          }
          for (var k = 0; k < 3; k++) {
            final t = from + random.nextInt(until - from);
            if (t < until - (kUnsureWords + 20) * stepMs) {
              sure[t] = map.placeAt(0, t);
            }
          }
          if (until < end && from == start) {
            expect(map.placeAt(0, end - 1).state, MapState.notMapped);
            expect(map.timeOf(5).state, MapTimeState.notMapped);
          }
        }
      }
      expect(sure.length, greaterThan(50));
      expect(maker.isComplete, isTrue);
      _expectTimes(map!, [
        for (var i = 20; i < 5980; i += 11) (i + 1, i * stepMs),
      ], within: 3 * stepMs);
      expect(map.textGaps, isEmpty);
      expect(map.soundGaps, isEmpty);
    });

    test('too few words say nothing, many that do not fit say no', () {
      final other = MapMaker(
        text: _book(madeWords(6000, 2)).text,
        fileDurationsMs: [end],
      )..add(piece(0, 60000));
      expect(other.result(), isA<MapUndecided>());
      other.add(piece(60000, 3300 * stepMs));
      expect(
        other.result(),
        isA<MapRefused>().having((r) => r.reason, 'why', MapRefusal.otherText),
      );
    });

    test('a long introduction before the book does not decide', () {
      final intro = spoken(madeWords(700, 55));
      final introMs = intro.last.endMs + 100;
      final maker = MapMaker(text: book.text, fileDurationsMs: [introMs, end])
        ..add(wholeFile(intro, introMs));
      expect(maker.result(), isA<MapUndecided>());
      final start = piece(0, 300 * stepMs);
      maker.add(
        HeardPiece(file: 1, fromMs: 0, toMs: start.toMs, words: start.words),
      );
      expect(maker.result(), isA<MapFits>());
    });

    test('the hint chooses between equal passages, and never misleads', () {
      final twice = [...novel, ...madeWords(30000, 61), ...novel];
      final text = _book(twice).text;
      for (final (hint, first) in [(30, 1), (36200, 36001)]) {
        final maker = MapMaker(text: text, fileDurationsMs: [end])
          ..add(piece(0, 60000), nearWord: hint);
        final map = _map(maker.result());
        expect(map.placeAt(0, 40000).word, closeTo(first + 100, 3));
      }
      final wrong = MapMaker(text: text, fileDurationsMs: [end])
        ..add(piece(0, 60000), nearWord: 15000);
      expect(wrong.result(), isA<MapFits>());
    });

    test('pieces outside the audio or given twice are refused', () {
      final maker = MapMaker(text: book.text, fileDurationsMs: [end])
        ..add(piece(1000, 2000));
      for (final (file, from, to) in [
        (0, 1500, 2500),
        (0, 500, 1001),
        (0, 1000, 2000),
        (0, 5, 5),
        (0, -1, 5),
        (0, 3000, end + 1),
        (1, 0, 5),
        (-1, 0, 5),
      ]) {
        expect(
          () => maker.add(
            HeardPiece(file: file, fromMs: from, toMs: to, words: const []),
          ),
          throwsArgumentError,
          reason: '$file $from $to',
        );
      }
    });
  });

  group('a real recording', () {
    final chapter = RealChapter.fixture(findRepoRoot().path);
    final all = [for (final p in chapter.paragraphs) ...wordsOf(p)];

    test('cuts and foreign passages of 12 words and more are found', () {
      final random = Random(23);
      var found = 0;
      var wrong = 0;
      const rounds = 40;
      for (var round = 0; round < rounds; round++) {
        final length = const [12, 16, 25, 50, 100][round % 5];
        final at = 100 + random.nextInt(all.length - length - 200);
        final cut = round.isEven;
        final book = _book([
          ...all.sublist(0, at),
          if (!cut) ...novel.sublist(at, at + length),
          ...all.sublist(cut ? at + length : at),
        ]);
        final map = _map(mapOfOneFile(book, chapter.heard, chapter.durationMs));
        final sound = map.soundGaps
            .where((g) => g.fromMs > 0 && g.toMs < chapter.durationMs)
            .length;
        final text = map.textGaps
            .where((g) => (g.words.first - at - 1).abs() <= 12)
            .length;
        if ((cut ? sound : text) == 1) found++;
        wrong += map.textGaps.length + sound - (cut ? sound : text);
      }
      printOnFailure('$found of $rounds found, $wrong wrong');
      expect(found, greaterThanOrEqualTo(rounds - 2));
      expect(wrong, 0);
    });

    test('a sentence and a block have their range of words', () {
      final book = MapBook([('Chapter 5', chapter.paragraphs)]);
      final map = _map(mapOfOneFile(book, chapter.heard, chapter.durationMs));
      const t = 600000;
      final word = map.placeAt(0, t).word;
      final sentence = book.sentenceAt(word);
      final block = blockWordsAt(book.space, word)!;
      expect(word, inInclusiveRange(sentence.first, sentence.last));
      expect(sentence.first, greaterThanOrEqualTo(block.first));
      expect(sentence.last, lessThanOrEqualTo(block.last));
      final next = map.files.single!.leaves(sentence, t)!;
      expect(map.placeAt(0, next - 1).word, sentence.last);
      expect(map.placeAt(0, next).word, sentence.last + 1);
      expect(blockWordsAt(book.space, 0), isNull);
      expect(blockWordsAt(book.space, book.words.length + 1), isNull);
    });
  });

  group('a book of 200,000 words', () {
    final long = madeWords(200000, 99, vocabulary: 20000);
    final book = _book(long);

    test('takes under ten seconds and under a megabyte', () {
      final random = Random(1);
      var ms = 0;
      final words = withSlips(
        [
          for (final w in long)
            HeardWord(w, ms += 150 + random.nextInt(450), ms + 120),
        ],
        20,
        7,
      );
      final watch = Stopwatch()..start();
      final result = mapOfOneFile(book, words, ms + 1000);
      final took = watch.elapsed;
      final bytes = encodeAudioTextMap(_map(result).files.single!).length;
      printOnFailure('$took, $bytes bytes, $result');
      expect(took, lessThan(budget(const Duration(seconds: 10))));
      expect(bytes, lessThan(1000000));
      expect(result.foundWords, greaterThan(180000));
    });

    test('nothing in common ends in bounded time', () {
      for (final (seed, vocabulary) in [(98, 20000), (97, 40)]) {
        final other = spoken(madeWords(200000, seed, vocabulary: vocabulary));
        final watch = Stopwatch()..start();
        final result = _heard(book, other);
        printOnFailure('$vocabulary: ${watch.elapsed}, $result');
        expect(result, isA<MapRefused>());
        expect(watch.elapsed, lessThan(budget(const Duration(seconds: 15))));
      }
      // The same few words on both sides.
      final few = madeWords(100000, 96, vocabulary: 3);
      final watch = Stopwatch()..start();
      _heard(_book(few), spoken(madeWords(100000, 95, vocabulary: 3)));
      printOnFailure('few: ${watch.elapsed}');
      expect(watch.elapsed, lessThan(budget(const Duration(seconds: 15))));
    });
  });
}
