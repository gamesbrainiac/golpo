// What counts as heard among the played stretches (add-book-summaries 3.1).
@Timeout(Duration(seconds: 30))
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

const _s = 1000;
const _min = 60 * _s;

void main() {
  test('nothing recorded: nothing heard', () async {
    expect(await const NoPlayedAudio().playedSpans('x'), isEmpty);
    expect(heardRuns(const []), isEmpty);
  });

  test('stretches in any order that touch or overlap are one', () {
    expect(
      heardRuns(const [
        PlayedSpan(5 * _min, 9 * _min),
        PlayedSpan(0, 3 * _min),
        PlayedSpan(3 * _min + 500, 6 * _min),
        PlayedSpan(1 * _min, 2 * _min),
      ]),
      const [PlayedSpan(0, 9 * _min)],
    );
  });

  test('impossible stretches are ignored', () {
    expect(
      heardRuns(const [
        PlayedSpan(-5 * _min, 5 * _min),
        PlayedSpan(5 * _min, 5 * _min),
        PlayedSpan(5 * _min, _min),
      ]),
      isEmpty,
    );
  });

  test('a jump ahead closes nothing', () {
    const played = [
      PlayedSpan(0, 20 * _min),
      PlayedSpan(300 * _min, 310 * _min),
    ];
    expect(heardRuns(played), played);
  });

  test('a small skip, also in two presses, does not cut the listening', () {
    expect(
      heardRuns(const [
        PlayedSpan(0, 20 * _min),
        PlayedSpan(20 * _min + 30 * _s, 20 * _min + 32 * _s),
        PlayedSpan(21 * _min + 2 * _s, 40 * _min),
      ]),
      const [PlayedSpan(0, 40 * _min)],
    );
  });

  test('skipping through the book in small steps is not listening', () {
    expect(
      heardRuns([
        const PlayedSpan(0, 20 * _min),
        for (var i = 0; i < 200; i++)
          PlayedSpan(
            20 * _min + i * 32 * _s + 30 * _s,
            20 * _min + i * 32 * _s + 32 * _s,
          ),
      ]),
      const [PlayedSpan(0, 20 * _min)],
    );
    // Also with a little more patience.
    expect(
      heardRuns([
        const PlayedSpan(0, 20 * _min),
        for (var i = 1; i < 100; i++)
          PlayedSpan(
            20 * _min + i * 90 * _s,
            20 * _min + i * 90 * _s + 15 * _s,
          ),
      ]).first,
      const PlayedSpan(0, 20 * _min),
    );
  });
}
