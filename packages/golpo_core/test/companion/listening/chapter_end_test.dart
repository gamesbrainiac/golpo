// Where the estimate is right after listening at the end of a chapter
// (locate-by-listening task 6.9, LOC-609): the whole way from the words heard
// over the search and the stored point to the place the reader is given.
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../support/listening_service_rig.dart';
import '../../support/listening_support.dart' show msPerWord;

const _endingBlock = endingStoryWords ~/ 40;

typedef _Words = List<RecognisedWord>;

/// The last [n] words are not in the answer.
_Words Function(_Words) _missing(int n) =>
    (words) => words.sublist(0, words.length - n);

/// The last [n] words are other words.
_Words Function(_Words) _misheard(int n) =>
    (words) => [
      ..._missing(n)(words),
      for (final w in words.skip(words.length - n))
        RecognisedWord('qqq${w.startMs}', startMs: w.startMs, endMs: w.endMs),
    ];

_Words _withoutTimes(_Words words) => [
  for (final w in words) RecognisedWord(w.text),
];

void main() {
  /// Listens at [endingSaidMs] plus [after], with a place found
  /// [earlier] ms before the last word. Returns the rig.
  Future<ListeningRig> find({
    int? earlier,
    bool heading = true,
    bool playing = false,
    int after = 0,
    _Words Function(_Words)? as,
  }) async {
    final rig = await ListeningRig.ending(heading: heading);
    await rig.start(shown: false);
    rig.recogniser.answer = (request) async {
      // Only now: with a place this near, Golpo would not have listened.
      if (earlier != null) {
        final out = await rig.heard.add(
          bookId: 'x',
          audioChapter: 0,
          audioMs: endingSaidMs - earlier,
          word: (endingSaidMs - earlier) ~/ msPerWord,
          chapter: rig.text.index.chapters.single,
          durationMs: endingSaidMs + endingTailMs,
        );
        expect(out.status, HeardPointStatus.stored);
      }
      final words = rig.wordsOf(request);
      return SpeechWindowWords(as == null ? words : as(words));
    };
    final at = Duration(milliseconds: endingSaidMs + after);
    if (playing) {
      rig.play(at);
    } else {
      rig
        ..play(at)
        ..pause(at);
    }
    // Hidden until now, so that only opening the tab listens.
    rig.recogniser.requests.clear();
    rig.service.textShown = true;
    await rig.service.settled;
    expect(rig.service.state.status, isA<ListeningPlaceSure>());
    return rig;
  }

  /// How many words the place is after the last one said, and its paragraph.
  Future<(int, int)> placeOf(ListeningRig rig, {int after = 0}) async {
    final at = (await rig.estimate(0)).at(endingSaidMs + after)!;
    return (at.word - endingSaidMs ~/ msPerWord, at.block);
  }

  for (final earlier in [null, 3000, 7000, 20000, 120000]) {
    final near = earlier == null ? 'no place' : 'a place ${earlier ~/ 1000} s';
    test('with $near before: at the last word heard', () async {
      for (final playing in [false, true]) {
        for (final as in [null, _withoutTimes]) {
          final rig = await find(earlier: earlier, playing: playing, as: as);
          expect(await placeOf(rig), (0, _endingBlock));
          expect(
            (await rig.estimate(0)).at(endingSaidMs)!.blockFraction,
            1,
            reason: 'the end of the paragraph',
          );
          // The rest of the audio has no text.
          expect(await placeOf(rig, after: endingTailMs), (0, _endingBlock));
        }
      }
    });

    test('with $near before and the last words lost: not behind the last one '
        'that was heard', () async {
      for (var n = 1; n <= 5; n++) {
        for (final as in [_missing(n), _misheard(n)]) {
          final rig = await find(earlier: earlier, as: as);
          final (off, block) = await placeOf(rig);
          expect(off, inInclusiveRange(-n, 0));
          expect(block, _endingBlock);
        }
      }
    });
  }

  test('silence after the last word does not move the place on', () async {
    final rig = await find(earlier: 7000, after: 4000);
    expect(await placeOf(rig, after: 4000), (0, _endingBlock));
  });

  test('notes that count as text: exact when every word was heard, as many '
      'words too far as were lost', () async {
    for (var n = 0; n <= 5; n++) {
      final rig = await find(earlier: 7000, heading: false, as: _missing(n));
      final (off, _) = await placeOf(rig);
      expect(off, inInclusiveRange(0, n));
    }
  });
}
