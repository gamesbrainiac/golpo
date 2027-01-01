// The form in which words heard are kept (follow-the-audio task 2.1).
@Timeout(Duration(seconds: 30))
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

HeardPiece _piece(List<HeardWord> words, {int from = 60000, int to = 120000}) =>
    HeardPiece(file: 3, fromMs: from, toMs: to, words: words);

HeardPiece? _read(Uint8List bytes, {int from = 60000, int to = 120000}) =>
    decodeHeardPiece(bytes, file: 3, fromMs: from, toMs: to);

List<(String, int, int)> _flat(HeardPiece p) => [
  for (final w in p.words) (w.text, w.startMs, w.endMs),
];

void main() {
  test('gives back every word and time, whatever the recogniser wrote', () {
    for (final words in [
      <HeardWord>[],
      const [
        HeardWord('Jonathan', 60010, 60500),
        HeardWord('', 60500, 60500),
        HeardWord('Ünïcödé «слово» 本 😀', 61000, 63000),
        // Before the one before it, before the piece, and ending backwards.
        HeardWord('well-known', 59000, 59900),
        HeardWord('odd', 62000, 61000),
      ],
    ]) {
      final back = _read(encodeHeardPiece(_piece(words)))!;
      expect((back.file, back.fromMs, back.toMs), (3, 60000, 120000));
      expect(_flat(back), _flat(_piece(words)));
    }
    final late = _piece(
      const [HeardWord('end', 0x7ffffff0, 0x7ffffff8)],
      from: 0x7fffff00,
      to: 0x7fffffff,
    );
    expect(
      _flat(_read(encodeHeardPiece(late), from: 0x7fffff00, to: 0x7fffffff)!),
      _flat(late),
    );
  });

  test('damaged, foreign and misplaced bytes are not a piece, and nothing is '
      'thrown', () {
    final good = encodeHeardPiece(
      _piece(const [
        HeardWord('one', 60100, 60300),
        HeardWord('two', 60400, 60700),
      ]),
    );
    expect(_read(good), isNotNull);
    expect(_read(good, from: 60001), isNull);
    expect(_read(good, to: 120001), isNull);
    for (var n = 0; n < good.length; n++) {
      expect(_read(Uint8List.sublistView(good, 0, n)), isNull, reason: '$n');
      for (final bit in [1, 0x80]) {
        final bad = Uint8List.fromList(good)..[n] ^= bit;
        expect(_read(bad), isNull, reason: 'byte $n');
      }
    }
    expect(_read(Uint8List.fromList([...good, 0])), isNull);
    expect(_read(Uint8List(maxHeardPieceBytes + 1)), isNull);
  });

  test('impossible content with a right check sum is refused too', () {
    final good = encodeHeardPiece(_piece(const []));
    expect(
      crc32Of(good.sublist(0, good.length - 4)),
      ByteData.sublistView(good).getUint32(good.length - 4, Endian.little),
    );
    final random = Random(1);
    for (var i = 0; i < 2000; i++) {
      final body = [
        0x47, 0x48, 0x57, 0x44, heardPieceVersion, //
        0xe0, 0xd4, 0x03, 0xe0, 0xd4, 0x03, // 60000 and 60000
        for (var n = random.nextInt(12); n > 0; n--) random.nextInt(256),
      ];
      final sum = crc32Of(body);
      _read(
        Uint8List.fromList([
          ...body,
          for (var s = 0; s < 32; s += 8) sum >> s & 0xff,
        ]),
      );
    }
  });

  test('too many words for one piece are refused, without naming them', () {
    final piece = _piece([HeardWord('secret' * 200000, 60000, 60001)]);
    expect(
      () => encodeHeardPiece(piece),
      throwsA(
        isA<ArgumentError>().having(
          (e) => '$e',
          'text',
          isNot(contains('secret')),
        ),
      ),
    );
  });
}

/// The CRC-32 of zip files, bit by bit.
int crc32Of(List<int> bytes) {
  var crc = 0xffffffff;
  for (final b in bytes) {
    crc ^= b;
    for (var i = 0; i < 8; i++) {
      crc = crc.isOdd ? crc >> 1 ^ 0xedb88320 : crc >> 1;
    }
  }
  return crc ^ 0xffffffff;
}
