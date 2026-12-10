/// Incremental CRC-32 (ISO-HDLC, the checksum zip stores for every entry).
library;

import 'dart:typed_data';

final Uint32List _table = () {
  // not-a-limit: the CRC-32 lookup table has one entry per byte value
  final table = Uint32List(256);
  // not-a-limit: one entry per byte value
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
    }
    table[n] = c;
  }
  return table;
}();

/// A running CRC-32 over bytes added in any number of chunks.
class Crc32 {
  int _crc = 0xFFFFFFFF;

  /// Adds [bytes] (`start` to `end`) to the checksum.
  void add(List<int> bytes, [int start = 0, int? end]) {
    final stop = end ?? bytes.length;
    var c = _crc;
    for (var i = start; i < stop; i++) {
      c = _table[(c ^ bytes[i]) & 0xFF] ^ (c >>> 8);
    }
    _crc = c;
  }

  /// The checksum of everything added so far.
  int get value => (_crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;

  /// The checksum of [bytes] in one call.
  static int of(List<int> bytes) => (Crc32()..add(bytes)).value;
}
