/// The words heard of one audio file as a file that only grows.
///
/// It begins with `GHWF`, a version byte, its own name (32 letters) and the
/// CRC-32 of all that. Then one record for each piece, in the order of the
/// work: where the piece starts and ends and the length of its bytes, the
/// CRC-32 of these three, and the bytes of `encodeHeardPiece`, which have a
/// check sum of their own. Numbers have four bytes, low byte first.
///
/// So a write that was cut off leaves a last record that is not whole: it is
/// not there, and the next piece takes its place. A record with damaged words
/// is passed over. Where a record does not say how long it is, the file ends. A
/// file that does not begin as it should is empty.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../../library/backup/zip_stream_writer.dart' show zipCrc32Update;
import 'heard_piece.dart';
import 'heard_piece_codec.dart';
import 'heard_word_files.dart';

const List<int> _mark = [0x47, 0x48, 0x57, 0x46];
const int _version = 1;
const int _recordHead = 16;

/// What a file holds, without the words.
final class _Index {
  /// Size of the file when it was looked at.
  int size = 0;

  /// Where the last whole record ends: the place of the next one.
  int end = 0;

  /// The stretches that were listened to, in the order of the audio.
  final List<({int fromMs, int toMs})> spans = [];
  int heardMs = 0;

  /// Where [fromMs] to [toMs] belongs in [spans], or null when it overlaps.
  int? placeOf(int fromMs, int toMs) {
    var low = 0;
    var high = spans.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      spans[mid].toMs <= fromMs ? low = mid + 1 : high = mid;
    }
    return low < spans.length && spans[low].fromMs < toMs ? null : low;
  }

  void add(int place, int fromMs, int toMs) {
    spans.insert(place, (fromMs: fromMs, toMs: toMs));
    heardMs += toMs - fromMs;
  }
}

/// What [HeardWordLog.append] did, for [HeardWordLog.takeBack].
typedef HeardWordAppend = ({String name, int from, int to});

/// Reads and writes the files of a [HeardWordFiles]. What each holds is
/// remembered, so after the first look one piece costs one small write however
/// long the file is. Calls must not overlap.
final class HeardWordLog {
  /// See the class.
  HeardWordLog(this._files);

  final HeardWordFiles _files;
  final Map<String, _Index> _known = {};

  /// How much of an audio file of [durationMs] was listened to.
  Future<int> heardMs(String name, {required int durationMs}) async =>
      (await _look(name, durationMs)).heardMs;

  /// The pieces in [name] in the order of the audio, as those of audio file
  /// [file] of [durationMs].
  Future<List<HeardPiece>> read(
    String name, {
    required int file,
    required int durationMs,
  }) async {
    final pieces = <HeardPiece>[];
    await _scan(name, durationMs, file: file, pieces: pieces);
    return pieces..sort((a, b) => a.fromMs.compareTo(b.fromMs));
  }

  /// Adds [piece], of which [body] is the coded form, in one write. Throws an
  /// [ArgumentError] when part of it is there already. After any other error
  /// it is not there.
  Future<HeardWordAppend> append(
    String name,
    HeardPiece piece,
    Uint8List body, {
    required int durationMs,
  }) async {
    final index = await _look(name, durationMs);
    final HeardPiece(:fromMs, :toMs) = piece;
    final place = index.placeOf(fromMs, toMs);
    if (place == null) {
      throw ArgumentError.value(piece, 'piece', 'listened to twice');
    }
    final from = index.end;
    final bytes =
        (BytesBuilder(copy: false)
              ..add(from == 0 ? _headOf(name) : const [])
              ..add(_summed(_numbers([fromMs, toMs, body.length])))
              ..add(body))
            .takeBytes();
    try {
      await _files.write(name, from, bytes);
    } on Object {
      await _cut(name, from);
      rethrow;
    }
    index
      ..add(place, fromMs, toMs)
      ..end = from + bytes.length
      ..size = from + bytes.length;
    return (name: name, from: from, to: index.end);
  }

  /// Removes what [append] added, unless something came after it.
  Future<void> takeBack(HeardWordAppend added) async {
    if (_known[added.name]?.end == added.to) {
      await _cut(added.name, added.from);
    }
  }

  /// Forgets what is known of all files but [names].
  void keepOnly(Set<String> names) =>
      _known.removeWhere((name, _) => !names.contains(name));

  /// Best effort, after an error: a rest of a record does not count anyway, and
  /// a whole one holds the right words.
  Future<void> _cut(String name, int at) async {
    _known.remove(name);
    try {
      at == 0
          ? await _files.delete(name)
          : await _files.write(name, at, Uint8List(0));
    } on Object {
      return;
    }
  }

  Future<_Index> _look(String name, int durationMs) async {
    final known = _known[name];
    return known != null && known.size == (await _files.length(name) ?? 0)
        ? known
        : _scan(name, durationMs);
  }

  Future<_Index> _scan(
    String name,
    int durationMs, {
    int file = 0,
    List<HeardPiece>? pieces,
  }) async {
    final index = _known[name] = _Index();
    final bytes = await _files.read(name);
    if (bytes == null) return index;
    index.size = bytes.length;
    final head = _headOf(name);
    if (bytes.length < head.length) return index;
    for (var i = 0; i < head.length; i++) {
      if (bytes[i] != head[i]) return index;
    }
    final data = ByteData.sublistView(bytes);
    var at = index.end = head.length;
    while (at + _recordHead <= bytes.length) {
      final sum = data.getUint32(at + 12, Endian.little);
      if (zipCrc32Update(0, Uint8List.sublistView(bytes, at, at + 12)) != sum) {
        break;
      }
      final fromMs = data.getUint32(at, Endian.little);
      final toMs = data.getUint32(at + 4, Endian.little);
      final start = at + _recordHead;
      final end = start + data.getUint32(at + 8, Endian.little);
      if (end > bytes.length) break;
      at = index.end = end;
      final piece = decodeHeardPiece(
        Uint8List.sublistView(bytes, start, end),
        file: file,
        fromMs: fromMs,
        toMs: toMs,
      );
      if (piece == null || toMs <= fromMs || toMs > durationMs) continue;
      final place = index.placeOf(fromMs, toMs);
      if (place == null) continue;
      index.add(place, fromMs, toMs);
      pieces?.add(piece);
    }
    return index;
  }

  static Uint8List _headOf(String name) =>
      _summed([..._mark, _version, ...ascii.encode(name)]);

  static Uint8List _numbers(List<int> values) {
    final data = ByteData(values.length * 4);
    for (final (i, v) in values.indexed) {
      data.setUint32(i * 4, v, Endian.little);
    }
    return data.buffer.asUint8List();
  }

  static Uint8List _summed(List<int> bytes) => Uint8List.fromList([
    ...bytes,
    ..._numbers([zipCrc32Update(0, Uint8List.fromList(bytes))]),
  ]);
}
