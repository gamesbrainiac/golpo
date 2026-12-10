/// A chapter as a container declares it, before normalisation.
library;

import 'dart:convert';
import 'dart:typed_data';

/// Most chapters kept from one file. Real audiobooks have at most a few
/// hundred; more is a hostile or broken file.
const int maxChapters = 10000;

/// Longest chapter title kept, in characters. Longer titles are cut.
const int maxTitleLength = 500;

/// Most bytes read for one chapter title before decoding.
const int maxTitleBytes = 4 * maxTitleLength;

/// One chapter marker as read from the file: start in milliseconds from the
/// start of the file and the title as stored (possibly empty).
final class RawChapter {
  const RawChapter(this.startMs, this.title);

  final int startMs;
  final String title;

  @override
  bool operator ==(Object other) =>
      other is RawChapter && other.startMs == startMs && other.title == title;

  @override
  int get hashCode => Object.hash(startMs, title);

  @override
  String toString() => 'RawChapter($startMs, $title)';
}

/// UTF-8 text, with invalid sequences replaced by U+FFFD (the normaliser
/// treats such a title as missing).
String decodeUtf8(List<int> bytes) => utf8.decode(bytes, allowMalformed: true);

/// UTF-16 text with an optional byte order mark; big-endian when there is
/// none unless [littleEndian] is set.
String decodeUtf16(Uint8List bytes, {bool littleEndian = false}) {
  var start = 0;
  var little = littleEndian;
  if (bytes.length >= 2) {
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      little = true;
      start = 2;
    } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      little = false;
      start = 2;
    }
  }
  final units = <int>[];
  for (var i = start; i + 1 < bytes.length; i += 2) {
    final unit = little
        ? bytes[i] | (bytes[i + 1] << 8)
        : (bytes[i] << 8) | bytes[i + 1];
    if (unit == 0) break;
    units.add(unit);
  }
  return String.fromCharCodes(units);
}

/// ISO-8859-1 text up to the first NUL.
String decodeLatin1(List<int> bytes) {
  final end = bytes.indexOf(0);
  return latin1.decode(end < 0 ? bytes : bytes.sublist(0, end));
}
