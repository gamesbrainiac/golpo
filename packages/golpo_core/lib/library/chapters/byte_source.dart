/// Bounded random-access reads for the chapter parsers.
library;

import 'dart:io';
import 'dart:typed_data';

/// Thrown by the chapter parsers when the bytes are not what a field says
/// they are. The chapter reader turns it into "no chapters".
final class MalformedChapterData implements Exception {
  const MalformedChapterData(this.message);

  final String message;

  @override
  String toString() => 'MalformedChapterData: $message';
}

/// Random access to a byte range, read on demand. Every read is checked
/// against the length, so a length field in a hostile file cannot make a
/// parser read past the end or allocate more than it asked for.
abstract interface class ByteSource {
  /// Total number of bytes.
  int get length;

  /// The [count] bytes at [offset]. Throws [MalformedChapterData] when the
  /// range is outside the source or larger than [maxRead].
  Uint8List read(int offset, int count);
}

/// Largest single read a parser may ask for (16 MB). Chapter data is a few
/// kilobytes; anything near this is a corrupt or hostile length field.
const int maxRead = 16 * 1024 * 1024;

void _checkRange(int offset, int count, int length) {
  if (offset < 0 || count < 0 || count > maxRead || offset > length - count) {
    throw MalformedChapterData(
      'read of $count bytes at $offset is outside 0..$length',
    );
  }
}

/// A [ByteSource] over an open file.
final class FileByteSource implements ByteSource {
  FileByteSource(this._file) : length = _file.lengthSync();

  final RandomAccessFile _file;

  @override
  final int length;

  @override
  Uint8List read(int offset, int count) {
    _checkRange(offset, count, length);
    if (count == 0) return Uint8List(0);
    _file.setPositionSync(offset);
    final bytes = _file.readSync(count);
    if (bytes.length != count) {
      throw MalformedChapterData('short read at $offset');
    }
    return bytes;
  }
}

/// A [ByteSource] over bytes already in memory.
final class MemoryByteSource implements ByteSource {
  MemoryByteSource(this._bytes);

  final Uint8List _bytes;

  @override
  int get length => _bytes.length;

  @override
  Uint8List read(int offset, int count) {
    _checkRange(offset, count, length);
    return Uint8List.sublistView(_bytes, offset, offset + count);
  }
}

/// Big-endian unsigned 16-bit integer at [i].
int be16(Uint8List b, int i) => (b[i] << 8) | b[i + 1];

/// Big-endian unsigned 32-bit integer at [i].
int be32(Uint8List b, int i) =>
    (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];

/// Big-endian 64-bit integer at [i], or -1 when it does not fit in 63 bits
/// (no real file has such a value; it marks the field as hostile).
int be64(Uint8List b, int i) {
  if (b[i] & 0x80 != 0) return -1;
  return (be32(b, i) << 32) | be32(b, i + 4);
}

/// Little-endian unsigned 32-bit integer at [i].
int le32(Uint8List b, int i) =>
    b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24);

/// Four ASCII characters at [i] (an atom type or a frame id).
String fourCc(Uint8List b, int i) =>
    String.fromCharCodes(Uint8List.sublistView(b, i, i + 4));

/// [value] in [timescale] units as milliseconds, without overflowing for
/// large 64-bit values. Returns -1 for a zero timescale, negative input or a
/// value beyond any real recording (2^40 seconds).
int unitsToMs(int value, int timescale) {
  if (timescale <= 0 || value < 0) return -1;
  if (value ~/ timescale >= 1 << 40) return -1;
  return (value ~/ timescale) * 1000 + (value % timescale) * 1000 ~/ timescale;
}
