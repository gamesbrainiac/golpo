// Maps as bytes, and bytes that are no map (MAP-102).
@Timeout(Duration(seconds: 30))
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

AudioTextMap _some(int seed) {
  final random = Random(seed);
  final zones = <MapZone>[];
  var ms = 0;
  var word = 0;
  for (var z = 0; z < 8; z++) {
    final state = MapState.values[random.nextInt(3)];
    if (state != MapState.read) {
      zones.add(MapZone(state, ms += 1 + random.nextInt(90000)));
      continue;
    }
    final points = <int>[];
    for (var p = random.nextInt(40); p >= 0; p--) {
      points.addAll([
        ms += random.nextInt(2000),
        word += 1 + random.nextInt(p == 3 ? 20000 : 4),
      ]);
    }
    zones.add(MapZone(state, ms += 1 + random.nextInt(400), points));
  }
  return AudioTextMap(durationMs: ms, textWords: 200000, zones: zones);
}

void _same(AudioTextMap a, AudioTextMap b) {
  expect(a.durationMs, b.durationMs);
  expect(a.textWords, b.textWords);
  expect(a.zoneCount, b.zoneCount);
  for (var z = 0; z < a.zoneCount; z++) {
    expect(a.stateOf(z), b.stateOf(z));
    expect(a.endOf(z), b.endOf(z));
    expect(a.pointsOf(z), b.pointsOf(z));
  }
}

Matcher _problem(MapFormatProblem problem) => throwsA(
  isA<MapFormatException>().having((e) => e.problem, 'problem', problem),
);

/// [bytes] with the right check sum, as somebody who means harm would write.
Uint8List _sealed(List<int> bytes) {
  final sum = zipCrc32Update(0, bytes);
  return Uint8List.fromList([
    ...bytes,
    for (var shift = 0; shift < 32; shift += 8) sum >> shift & 0xff,
  ]);
}

void main() {
  AudioTextMap read(List<int> bytes, {int? durationMs}) => decodeAudioTextMap(
    Uint8List.fromList(bytes),
    textWords: 200000,
    durationMs: durationMs,
  );

  test('a map comes back as it was', () {
    for (var seed = 0; seed < 50; seed++) {
      final map = _some(seed);
      final bytes = encodeAudioTextMap(map);
      _same(read(bytes, durationMs: map.durationMs), map);
      expect(encodeAudioTextMap(read(bytes)), bytes);
    }
    final empty = AudioTextMap(
      durationMs: 0,
      textWords: 200000,
      zones: const [],
    );
    _same(read(encodeAudioTextMap(empty)), empty);
  });

  test('every cut and every changed byte is noticed', () {
    final bytes = encodeAudioTextMap(_some(3));
    for (var n = 0; n < bytes.length; n++) {
      expect(
        () => read(bytes.sublist(0, n)),
        throwsA(isA<MapFormatException>()),
      );
      for (final change in [1, 0x80, 0xff]) {
        final changed = Uint8List.fromList(bytes)..[n] ^= change;
        expect(() => read(changed), throwsA(isA<MapFormatException>()));
      }
    }
    expect(() => read([...bytes, 0]), _problem(MapFormatProblem.checkSum));
  });

  test('each kind of problem has its name', () {
    final bytes = encodeAudioTextMap(_some(3));
    expect(() => read(const []), _problem(MapFormatProblem.size));
    expect(
      () => read(Uint8List(maxAudioTextMapBytes + 1)),
      _problem(MapFormatProblem.size),
    );
    expect(
      () => read('{"v":1}   '.codeUnits),
      _problem(MapFormatProblem.notAMap),
    );
    expect(
      () => read(Uint8List.fromList(bytes)..[4] = audioTextMapVersion + 1),
      _problem(MapFormatProblem.version),
    );
    expect(
      () => read(Uint8List.fromList(bytes)..[9] ^= 4),
      _problem(MapFormatProblem.checkSum),
    );
    expect(
      () => decodeAudioTextMap(bytes, textWords: 199999),
      _problem(MapFormatProblem.other),
    );
    expect(() => read(bytes, durationMs: 1), _problem(MapFormatProblem.other));
  });

  test('impossible content with a right check sum is refused', () {
    const head = [0x47, 0x41, 0x54, 0x4d, audioTextMapVersion];
    const words = [0xc0, 0x9a, 0x0c]; // 200000
    for (final (content, why) in const [
      ([100, ...words, 0], 'the file is not covered'),
      ([100, ...words, 1, 1, 99], 'nor here'),
      ([100, ...words, 1, 1, 101], 'a zone past the end'),
      ([100, ...words, 1, 3, 100], 'an unknown state'),
      ([100, ...words, 2, 1, 0, 1, 100], 'an empty zone'),
      ([100, ...words, 1, 0, 100, 0], 'no points'),
      ([100, ...words, 1, 0, 100, 1, 5, 0], 'word 0'),
      ([100, ...words, 1, 0, 100, 1, 100, 1], 'a word at the end of the zone'),
      ([100, ...words, 1, 0, 100, 2, 5, 1, 5, 0], 'a word twice'),
      ([100, ...words, 1, 0, 100, 1, 5, 0xc1, 0x9a, 0x0c], 'a word too many'),
      ([100, ...words, 1, 1, 100, 0], 'something after the end'),
      ([100, ...words, 1, 1, 0xe4, 0], 'a number longer than needed'),
      (
        [100, ...words, 0xff, 0xff, 0xff, 0xff, 0x07, 1, 100],
        'two thousand million zones',
      ),
      (
        [100, ...words, 1, 0, 100, 0xff, 0xff, 0xff, 0xff, 0x07, 5, 1],
        'as many points',
      ),
      ([0xff, 0xff, 0xff, 0xff, 0xff, 0x01, ...words, 0], 'a number too long'),
      ([0xff, 0xff, 0xff, 0xff, 0x0f, ...words, 0], 'a number too large'),
      ([100], 'an early end'),
    ]) {
      expect(
        () => read(_sealed([...head, ...content])),
        _problem(MapFormatProblem.content),
        reason: why,
      );
    }
    _same(
      read(_sealed([...head, 100, ...words, 1, 1, 100])),
      AudioTextMap(
        durationMs: 100,
        textWords: 200000,
        zones: const [MapZone(MapState.notInText, 100)],
      ),
    );
  });

  test('made-up bytes give a map that holds or the one exception', () {
    final random = Random(11);
    var maps = 0;
    for (var round = 0; round < 20000; round++) {
      final good = encodeAudioTextMap(_some(round % 7));
      final bytes = good.sublist(0, good.length - 4);
      for (var c = random.nextInt(4); c >= 0; c--) {
        bytes[5 + random.nextInt(bytes.length - 5)] = random.nextInt(256);
      }
      try {
        final map = read(_sealed(bytes));
        maps++;
        for (var q = 0; q < 5; q++) {
          final place = map.placeAt(random.nextInt(map.durationMs + 1));
          expect(place.word, inInclusiveRange(0, 200000));
        }
        BookAudioMap([map]).timeOf(1 + random.nextInt(200000));
      } on MapFormatException {
        continue;
      }
    }
    expect(maps, greaterThan(100));
  });
}
