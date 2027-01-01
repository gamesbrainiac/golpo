/// A map as bytes, one block per audio file.
///
/// `GATM`, a version byte, then numbers as variable-length integers (7 bits a
/// byte, low bits first, never longer than needed): length of the file, words
/// of the text, number of zones; for each zone its state, its length and, where
/// the text is read, the number of points and for each point the steps in time
/// and in words. At the end the CRC-32 of everything before, low byte first.
///
/// Bytes from a damaged or foreign file are never trusted: whatever is not
/// exactly what [encodeAudioTextMap] writes is a [MapFormatException].
library;

import 'dart:typed_data';

import '../../../library/backup/zip_stream_writer.dart' show zipCrc32Update;
import 'audio_text_map.dart';

/// The version of the format AND of the counting of words below it: a map of
/// another version is made again.
const int audioTextMapVersion = 1;

/// The most bytes of the map of one file: over a million words. A point takes
/// two bytes or more, so this bounds the memory of reading too.
const int maxAudioTextMapBytes = 4 * 1024 * 1024;

const List<int> _mark = [0x47, 0x41, 0x54, 0x4d];
const int _mostNumber = 0x7fffffff;

/// What is wrong with the bytes of a map.
enum MapFormatProblem {
  /// None, or more than [maxAudioTextMapBytes].
  size,

  /// Not a map at all.
  notAMap,

  /// A map of another [audioTextMapVersion].
  version,

  /// The check sum differs: damaged.
  checkSum,

  /// The check sum is right and the content impossible.
  content,

  /// A good map, but of another text or another audio file.
  other,
}

/// Bytes that are not a map, or not the one that was asked for.
final class MapFormatException implements Exception {
  /// See [problem].
  const MapFormatException(this.problem);

  /// What is wrong.
  final MapFormatProblem problem;

  @override
  String toString() => 'MapFormatException(${problem.name})';
}

/// [map] as bytes. Throws a [MapFormatException] when they would be more than
/// [maxAudioTextMapBytes].
Uint8List encodeAudioTextMap(AudioTextMap map) {
  final out = BytesBuilder()
    ..add(_mark)
    ..addByte(audioTextMapVersion);
  void number(int value) {
    var v = value;
    while (v > 0x7f) {
      out.addByte(v & 0x7f | 0x80);
      v >>= 7;
    }
    out.addByte(v);
  }

  number(map.durationMs);
  number(map.textWords);
  number(map.zoneCount);
  var word = 0;
  for (var z = 0; z < map.zoneCount; z++) {
    var time = map.startOf(z);
    out.addByte(map.stateOf(z).index);
    number(map.endOf(z) - time);
    if (map.stateOf(z) != MapState.read) continue;
    final points = map.pointsOf(z);
    number(points.length ~/ 2);
    for (var p = 0; p < points.length; p += 2) {
      number(points[p] - time);
      number(points[p + 1] - word);
      time = points[p];
      word = points[p + 1];
    }
  }
  final sum = zipCrc32Update(0, out.toBytes());
  for (var shift = 0; shift < 32; shift += 8) {
    out.addByte(sum >> shift & 0xff);
  }
  if (out.length > maxAudioTextMapBytes) {
    throw const MapFormatException(MapFormatProblem.size);
  }
  return out.takeBytes();
}

/// The map in [bytes], which must be one of a text of [textWords] words and,
/// when [durationMs] is given, of a file of that length. Throws a
/// [MapFormatException] for anything else, and nothing but that.
AudioTextMap decodeAudioTextMap(
  Uint8List bytes, {
  required int textWords,
  int? durationMs,
}) {
  Never fail(MapFormatProblem problem) => throw MapFormatException(problem);

  final end = bytes.length - 4;
  if (bytes.isEmpty || bytes.length > maxAudioTextMapBytes) {
    fail(MapFormatProblem.size);
  }
  if (end < _mark.length + 1) fail(MapFormatProblem.notAMap);
  for (var i = 0; i < _mark.length; i++) {
    if (bytes[i] != _mark[i]) fail(MapFormatProblem.notAMap);
  }
  if (bytes[_mark.length] != audioTextMapVersion) {
    fail(MapFormatProblem.version);
  }
  final sum = ByteData.sublistView(bytes).getUint32(end, Endian.little);
  if (zipCrc32Update(0, Uint8List.sublistView(bytes, 0, end)) != sum) {
    fail(MapFormatProblem.checkSum);
  }

  var at = _mark.length + 1;
  int byte() => at < end ? bytes[at++] : fail(MapFormatProblem.content);
  int number() {
    var value = 0;
    for (var shift = 0; shift < 35; shift += 7) {
      final b = byte();
      value |= (b & 0x7f) << shift;
      if (b < 0x80) {
        if (b == 0 && shift > 0 || value > _mostNumber) break;
        return value;
      }
    }
    fail(MapFormatProblem.content);
  }

  final duration = number();
  final words = number();
  // Nothing is set aside for a number that the bytes left cannot hold.
  int count(int bytesEach) {
    final n = number();
    return n > (end - at) ~/ bytesEach ? fail(MapFormatProblem.content) : n;
  }

  final zones = <MapZone>[];
  var time = 0;
  var word = 0;
  for (var left = count(2); left > 0; left--) {
    final state = byte();
    if (state >= MapState.values.length) fail(MapFormatProblem.content);
    final to = time + number();
    if (to > duration) fail(MapFormatProblem.content);
    if (state != MapState.read.index) {
      zones.add(MapZone(MapState.values[state], to));
    } else {
      final points = Int32List(count(2) * 2);
      for (var p = 0; p < points.length; p += 2) {
        time += number();
        word += number();
        if (time > duration || word > words) fail(MapFormatProblem.content);
        points[p] = time;
        points[p + 1] = word;
      }
      zones.add(MapZone(MapState.read, to, points));
    }
    time = to;
  }
  if (at != end) fail(MapFormatProblem.content);
  final AudioTextMap map;
  try {
    map = AudioTextMap(durationMs: duration, textWords: words, zones: zones);
  } on ArgumentError {
    fail(MapFormatProblem.content);
  }
  if (words != textWords || (durationMs != null && duration != durationMs)) {
    fail(MapFormatProblem.other);
  }
  return map;
}
