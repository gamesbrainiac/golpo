// Maps of different runs laid side by side (follow-the-audio task 2.1).
@Timeout(Duration(seconds: 30))
library;

import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/src/companion/map/map_join.dart';
import 'package:test/test.dart';

/// A file of 100 s where words [first] to [last] are read evenly.
AudioTextMap _read(int first, int last) => AudioTextMap(
  durationMs: 100000,
  textWords: 1000,
  zones: [
    MapZone(MapState.read, 100000, [
      0,
      first,
      if (last > first) ...[99000, last],
    ]),
  ],
);

void main() {
  test('done maps stay, and fresh ones that fit stay as they are', () {
    final done = _read(101, 200);
    final before = _read(1, 100);
    final after = _read(201, 300);
    final joined = joinMaps([null, done, null], [before, _read(5, 9), after]);
    expect(joined[0], same(before));
    expect(joined[1], same(done));
    expect(joined[2], same(after));
    expect(joinMaps([null], [null]), [null]);
  });

  test('a fresh map gives up the words its done neighbours have', () {
    final joined = joinMaps(
      [_read(1, 110), null, _read(191, 300)],
      [null, _read(101, 200), null],
    );
    final map = joined[1]!;
    final words = map.wordsOf(1)!;
    expect(words, (first: 111, last: 190));
    expect(map.placeAt(5000).state, MapState.notInText);
    expect(map.placeAt(95000).state, MapState.notInText);
    for (final word in [111, 150, 190]) {
      expect(map.timeIn(1, word), closeTo(_read(101, 200).timeIn(0, word), 1));
    }
    BookAudioMap(joined);
  });

  test('a fresh map whose words are all taken has no words left', () {
    final map = joinMaps([_read(1, 200), null], [null, _read(50, 60)])[1]!;
    expect((map.zoneCount, map.stateOf(0)), (1, MapState.notInText));
  });

  test('property: any two runs make a book', () {
    final random = Random(201);
    for (var i = 0; i < 2000; i++) {
      List<AudioTextMap?> run() {
        var word = 0;
        return [
          for (var f = 0; f < 5; f++)
            if (random.nextInt(4) == 0)
              null
            else
              () {
                final zones = <MapZone>[];
                var ms = 0;
                while (ms < 100) {
                  final end = min(100, ms + 1 + random.nextInt(50));
                  final points = <int>[];
                  for (var t = ms; t < end; t += random.nextInt(9)) {
                    if (points.length > 8) break;
                    points.addAll([t, word += 1 + random.nextInt(20)]);
                  }
                  final state = MapState.values[random.nextInt(3)];
                  zones.add(
                    MapZone(state, end, state == MapState.read ? points : []),
                  );
                  ms = end;
                }
                return AudioTextMap(
                  durationMs: 100,
                  textWords: 2000,
                  zones: zones,
                );
              }(),
        ];
      }

      final first = run();
      final done = [for (final m in first) random.nextBool() ? m : null];
      final joined = joinMaps(done, run());
      BookAudioMap(joined);
      for (var f = 0; f < 5; f++) {
        if (done[f] != null) expect(joined[f], same(done[f]));
      }
    }
  });
}
