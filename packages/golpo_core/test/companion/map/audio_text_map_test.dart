// Looking up times and words in a map (MAP-102).
@Timeout(Duration(seconds: 30))
library;

import 'dart:math';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  // 0 to 1 s foreign, 1 to 5 s words 3 to 7, 5 to 8 s foreign, 8 to 10 s words
  // 30 to 31, 10 to 12 s words 50 to 51, then nobody listened.
  final map = AudioTextMap(
    durationMs: 20000,
    textWords: 100,
    zones: const [
      MapZone(MapState.notInText, 1000),
      MapZone(MapState.read, 5000, [1000, 3, 3000, 5, 4000, 7]),
      MapZone(MapState.notInText, 8000),
      MapZone(MapState.read, 10000, [8500, 30, 9000, 31]),
      MapZone(MapState.read, 12000, [10000, 50, 11000, 51]),
      MapZone(MapState.notMapped, 20000),
    ],
  );
  final book = BookAudioMap([map]);

  test('a time leads to its word and to the next change', () {
    MapPlace read(int word, int? until) => MapPlace(MapState.read, word, until);
    expect(map.placeAt(1000), read(3, 2000));
    expect(map.placeAt(1999), read(3, 2000));
    expect(map.placeAt(2000), read(4, 3000));
    expect(map.placeAt(3499), read(5, 3500));
    expect(map.placeAt(3500), read(6, 4000));
    expect(map.placeAt(4999), read(7, 5000));
    // Before the first word of a part its mark already stands.
    expect(map.placeAt(8000), read(30, 9000));
    expect(map.placeAt(9999), read(31, 10000));
  });

  test('a time in a gap, an unknown part and outside the file', () {
    expect(map.placeAt(0), const MapPlace(MapState.notInText, 0, 1000));
    expect(map.placeAt(-5), map.placeAt(0));
    expect(map.placeAt(5000), const MapPlace(MapState.notInText, 7, 8000));
    expect(map.placeAt(12000), const MapPlace(MapState.notMapped, 51, null));
    expect(map.placeAt(99999), map.placeAt(19999));
    expect(book.placeAt(0, 5000), map.placeAt(5000));
    for (final file in [-1, 1]) {
      expect(
        book.placeAt(file, 5000),
        const MapPlace(MapState.notMapped, 0, null),
      );
    }
    final nothing = AudioTextMap(durationMs: 0, textWords: 9, zones: const []);
    expect(nothing.placeAt(0).state, MapState.notMapped);
  });

  test('one timer is enough for a sentence', () {
    expect(map.leaves((first: 3, last: 5), 1200), 3500);
    expect(map.leaves((first: 3, last: 7), 1200), 5000);
    expect(map.leaves((first: 6, last: 20), 3600), 5000);
    // The narrator passes over words of a block that goes on.
    expect(map.leaves((first: 30, last: 50), 8500), 11000);
    expect(map.leaves((first: 30, last: 40), 8500), 10000);
    expect(map.leaves((first: 50, last: 60), 10000), 12000);
    // Not in the sentence: the next change.
    expect(map.leaves((first: 3, last: 5), 6000), 8000);
    expect(map.leaves((first: 30, last: 31), 1200), 2000);
  });

  test('nothing changes any more after the last word of a file', () {
    final end = AudioTextMap(
      durationMs: 1000,
      textWords: 2,
      zones: const [
        MapZone(MapState.read, 1000, [0, 1, 500, 2]),
      ],
    );
    expect(end.placeAt(600).untilMs, isNull);
    expect(end.leaves((first: 1, last: 2), 0), isNull);
  });

  test('a word leads to its time, in gaps to where the audio goes on', () {
    MapTime time(MapTimeState state, int ms) => MapTime(state, 0, ms);
    expect(book.timeOf(3), time(MapTimeState.read, 1000));
    expect(book.timeOf(6), time(MapTimeState.read, 3500));
    expect(book.timeOf(31), time(MapTimeState.read, 9000));
    expect(book.timeOf(1), time(MapTimeState.notRead, 1000));
    expect(book.timeOf(8), time(MapTimeState.notRead, 8500));
    expect(book.timeOf(32), time(MapTimeState.notRead, 10000));
    for (final word in [0, -1, 52, 100, 101]) {
      expect(book.timeOf(word), const MapTime(MapTimeState.notMapped));
    }
    expect(book.soundGaps, [
      (file: 0, fromMs: 0, toMs: 1000),
      (file: 0, fromMs: 5000, toMs: 8000),
    ]);
    expect(book.textGaps, [
      (words: (first: 8, last: 29), file: 0, ms: 8500),
      (words: (first: 32, last: 49), file: 0, ms: 10000),
    ]);
  });

  test('several files, one of them without a map', () {
    AudioTextMap whole(int first, int last) => AudioTextMap(
      durationMs: 1000,
      textWords: 100,
      zones: [
        MapZone(MapState.read, 1000, [0, first, 900, last]),
      ],
    );
    final all = BookAudioMap([
      whole(1, 10),
      whole(31, 40),
      null,
      whole(61, 70),
    ]);
    expect(all.isComplete, isFalse);
    expect(all.timeOf(40), const MapTime(MapTimeState.read, 1, 900));
    expect(all.timeOf(20), const MapTime(MapTimeState.notRead, 1, 0));
    expect(all.timeOf(50), const MapTime(MapTimeState.notMapped));
    expect(all.timeOf(61), const MapTime(MapTimeState.read, 3, 0));
    expect(all.timeOf(99), const MapTime(MapTimeState.notRead, 3, 1000));
    expect(all.textGaps.map((g) => g.words), [
      (first: 11, last: 30),
      (first: 71, last: 100),
    ]);
    expect(
      () => BookAudioMap([whole(31, 40), whole(1, 10)]),
      throwsArgumentError,
    );
    final none = BookAudioMap([null]);
    expect(none.timeOf(1).state, MapTimeState.notMapped);
    expect(none.textGaps, isEmpty);
  });

  test('both directions agree everywhere, also between uneven points', () {
    final random = Random(7);
    for (var round = 0; round < 60; round++) {
      final points = <int>[];
      var ms = random.nextInt(50);
      var word = 1 + random.nextInt(5);
      for (var p = 0; p < 12; p++) {
        points.addAll([ms, word]);
        ms += random.nextInt(round.isEven ? 900 : 9);
        word += 1 + random.nextInt(9);
      }
      final duration = points[22] + 1 + random.nextInt(100);
      final map = AudioTextMap(
        durationMs: duration,
        textWords: 500,
        zones: [MapZone(MapState.read, duration, points)],
      );
      final (:first, :last) = map.wordsOf(0)!;
      final times = [for (var w = first; w <= last; w++) map.timeIn(0, w)];
      var expected = first;
      for (var t = 0; t < duration; t++) {
        while (expected < last && times[expected + 1 - first] <= t) {
          expected++;
        }
        final place = map.placeAt(t);
        expect(place.word, expected);
        expect(
          place.untilMs,
          expected == last ? null : times[expected + 1 - first],
        );
      }
    }
  });

  test('zones that do not cover the file or do not rise are refused', () {
    AudioTextMap make(List<MapZone> zones) =>
        AudioTextMap(durationMs: 100, textWords: 10, zones: zones);
    const gap = MapState.notInText;
    const read = MapState.read;
    for (final zones in const [
      <MapZone>[],
      [MapZone(gap, 99)],
      [MapZone(gap, 101)],
      [MapZone(gap, 0), MapZone(gap, 100)],
      [
        MapZone(gap, 100, [1, 1]),
      ],
      [MapZone(read, 100)],
      [
        MapZone(read, 100, [1]),
      ],
      [
        MapZone(read, 100, [100, 1]),
      ],
      [
        MapZone(read, 100, [1, 0]),
      ],
      [
        MapZone(read, 100, [1, 11]),
      ],
      [
        MapZone(read, 100, [5, 1, 4, 2]),
      ],
      [
        MapZone(read, 100, [5, 2, 6, 2]),
      ],
      [
        MapZone(gap, 50),
        MapZone(read, 100, [49, 2]),
      ],
      [
        MapZone(read, 50, [0, 2]),
        MapZone(read, 100, [60, 2]),
      ],
    ]) {
      expect(() => make(zones), throwsArgumentError, reason: '${zones.length}');
    }
    expect(() => map.timeIn(0, 3), throwsRangeError);
    expect(() => map.timeIn(1, 8), throwsRangeError);
  });
}
