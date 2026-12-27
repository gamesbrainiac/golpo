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

  List<Map<String, Object?>> samplesOf(String file) =>
      ((jsonDecode(File('test/fixtures/listening/$file').readAsStringSync())
                  as Map<String, Object?>)['samples']!
              as List)
          .cast();

  HeardWindow heardIn(Map<String, Object?> sample, int lengthMs) => HeardWindow(
    startMs: 0,
    endMs: lengthMs,
    words: [
      for (final w in (sample['heard']! as List).cast<List<Object?>>())
        RecognisedWord(
          w[0]! as String,
          startMs: w[1] as int?,
          endMs: w[2] as int?,
          confidence: (w[3] as num?)?.toDouble(),
        ),
    ],
  );

  /// Where [text] (as printed) ends: its chapter and last counted word, found
  /// by comparing word for word, not by the search under test.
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

  /// [heard] is found where [text] ends at [textEndMs], with the matched
  /// chapter and without any estimate.
  Future<void> isFound(HeardWindow heard, String text, int textEndMs) async {
    final (chapter, last) = placeOf(text);
    for (final estimate in [book.estimateFor(chapter), null]) {
      final result = await book.find(heard, estimate: estimate);
      expect(result, isA<ListeningFound>());
      result as ListeningFound;
      expect(result.chapter, chapter);
      // Three words a second between the two moments; the truth itself is
      // good to about two words.
      final between = (textEndMs - result.audioMs) / 330;
      expect(result.wordOffset, closeTo(last - between, 4));
    }
  }

  group('real recognitions of a human narrator', () {
    for (final s in samplesOf('human-recognitions.json')) {
      test(
        '${s['engine']}, section ${s['section']} at ${s['atSecond']} s',
        () async {
          final heard = heardIn(s, 15000);
          final text = s['text'] as String?;
          if (text != null) {
            await isFound(heard, text, s['textEndMs']! as int);
          } else {
            expect(await book.find(heard), isNot(isA<ListeningFound>()));
          }
        },
      );
    }
  });

  group('real recognitions of synthetic voices', () {
    for (final (i, s) in samplesOf('synthetic-recognitions.json').indexed) {
      final seconds = s['seconds']! as int;
      test('$i: ${s['engine']}, ${s['kind']}, $seconds s', () async {
        final heard = heardIn(s, seconds * 1000);
        final text = s['text'] as String?;
        // Music, silence, an announcement; and the alphabet, whose letters
        // come back as "FGHIJK".
        if (text == null ||
            countWords(text) < 5 ||
            text.contains('a b c d e f g')) {
          expect(await book.find(heard), isNot(isA<ListeningFound>()));
        } else {
          await isFound(heard, text, heard.endMs);
        }
      });
    }
  });
}
