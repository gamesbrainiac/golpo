// How often the search by listening (LOC-201) is right, unsure and WRONG when
// the recogniser makes mistakes: made mistakes at fixed rates and seeds, and a
// few real recognitions.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/listening_support.dart';

const _windows = [15, 25, 35, 50];
const _rates = [0, 10, 20, 30, 40];

void main() {
  late ListeningBook book;
  setUpAll(() async => book = await beaconBook());

  /// [trials] windows per size and rate; [estimate] gives the estimate for
  /// narrated chapter `c` and by how much the audio is shifted against it.
  Future<Map<(int, int), ListeningTally>> run(
    int trials,
    (ChapterEstimate?, int) Function(int c, Random random) estimate,
  ) async {
    final out = <(int, int), ListeningTally>{};
    for (final size in _windows) {
      for (final rate in _rates) {
        final random = Random(size * 100 + rate);
        final tally = out[(size, rate)] = ListeningTally();
        while (tally.total < trials) {
          final c = random.nextInt(book.words.length);
          final length = book.words[c].length;
          if (length <= size) continue;
          final from = random.nextInt(length - size);
          final (current, shiftMs) = estimate(c, random);
          final heard = hearWithErrors(
            book,
            c,
            from,
            size,
            rate / 100,
            random, //
            shiftMs: shiftMs,
          );
          tally.add(
            await book.find(heard, estimate: current),
            c,
            shiftMs: shiftMs,
            note: heard.words.map((w) => w.text).join(' '),
          );
        }
      }
    }
    return out;
  }

  void check(
    Map<(int, int), ListeningTally> tallies, {
    required double Function(int size, int rate) found,
  }) {
    tallies.forEach((key, tally) {
      final (size, rate) = key;
      final reason = '$size words, $rate % errors: $tally\n${tally.wrongs}';
      expect(tally.wrong / tally.total, lessThan(0.005), reason: reason);
      expect(
        tally.found / tally.total,
        greaterThanOrEqualTo(found(size, rate)),
        reason: reason,
      );
    });
  }

  test('the matched chapter, the estimate up to 8 % off', () async {
    check(
      await run(200, (c, random) {
        final length = book.words[c].length;
        final off = ((random.nextDouble() - 0.5) * 0.16 * length).round();
        return (book.estimateFor(c), off * msPerWord);
      }),
      found: (size, rate) => size == 15 && rate > 30 ? 0.9 : 0.97,
    );
  });

  test('no estimate: the whole book', () async {
    check(
      await run(15, (c, random) => (null, 0)),
      found: (size, rate) => rate > 30 ? (size == 15 ? 0.7 : 0.85) : 0.9,
    );
  });

  group('real recognitions', () {
    final json = jsonDecode(
      File('test/fixtures/listening/real-recognitions.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final samples = (json['samples']! as List).cast<Map<String, Object?>>();

    /// Where [text] (as printed) ends: its chapter and last counted word.
    (int, int) placeOf(String text) {
      final wanted = ListeningBook('', [
        chapterOf('0', [text]),
      ]).words.single;
      final key = wanted.join(' ');
      final hits = <(int, int)>[];
      for (var c = 0; c < book.words.length; c++) {
        for (var i = 0; i + wanted.length <= book.words[c].length; i++) {
          if (book.words[c][i] == wanted.first &&
              book.words[c].sublist(i, i + wanted.length).join(' ') == key) {
            hits.add((c, i + wanted.length));
          }
        }
      }
      expect(hits, hasLength(1), reason: text);
      return hits.single;
    }

    for (final (i, s) in samples.indexed) {
      final text = s['text'] as String?;
      final seconds = s['seconds']! as int;
      test('$i: ${s['engine']}, ${s['kind']}, $seconds s', () async {
        final words = [
          for (final w in (s['heard']! as List).cast<List<Object?>>())
            HeardWord(
              w[0]! as String,
              startMs: w[1] as int?,
              endMs: w[2] as int?,
              confidence: (w[3] as num?)?.toDouble(),
            ),
        ];
        final heard = HeardWindow(
          words: words,
          startMs: 0,
          endMs: seconds * 1000,
        );
        if (text == null || countWords(text) < 5) {
          expect(await book.find(heard), isNot(isA<ListeningFound>()));
          return;
        }
        final (chapter, last) = placeOf(text);
        for (final estimate in [book.estimateFor(chapter), null]) {
          final result = await book.find(heard, estimate: estimate);
          if (text.contains('a b c d e f g')) {
            // Letters come back as "FGHIJK": honest doubt.
            expect(result, isA<ListeningUnsure>());
            continue;
          }
          expect(result, isA<ListeningFound>());
          result as ListeningFound;
          expect(result.chapter, chapter);
          // The words between the hit and the end of the window, at the
          // window's own pace. The truth itself is good to two words.
          final rest = (heard.endMs - result.audioMs) / 330;
          expect(result.wordOffset, closeTo(last - rest, 4));
        }
      });
    }
  });
}
