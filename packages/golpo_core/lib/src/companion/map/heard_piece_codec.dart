/// The words of a piece as bytes, one record of a `HeardWordLog`.
///
/// `GHWD`, a version byte, then numbers as variable-length integers (7 bits a
/// byte, low bits first): start and length of the piece, number of words; for
/// each word how far it starts after the word before (the first one: after the
/// start of the piece) and how long it is, both with the sign in the lowest
/// bit, and its length in bytes before its UTF-8. At the end the CRC-32 of
/// everything before, low byte first.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../../library/backup/zip_stream_writer.dart' show zipCrc32Update;
import 'heard_piece.dart';

/// The version of the format.
const int heardPieceVersion = 1;

/// The most bytes of one piece: about ten hours of speech. A minute of speech
/// takes about 1.6 kB.
const int maxHeardPieceBytes = 1024 * 1024;

const List<int> _mark = [0x47, 0x48, 0x57, 0x44];
const int _mostNumber = 0xffffffff;

/// The times and words of [piece] as bytes, without the number of its file.
/// Throws an [ArgumentError] when they would be more than
/// [maxHeardPieceBytes].
Uint8List encodeHeardPiece(HeardPiece piece) {
  final out = BytesBuilder()
    ..add(_mark)
    ..addByte(heardPieceVersion);
  void number(int value) {
    var v = value;
    while (v > 0x7f) {
      out.addByte(v & 0x7f | 0x80);
      v >>= 7;
    }
    out.addByte(v);
  }

  void signed(int value) => number(value < 0 ? -value * 2 - 1 : value * 2);

  number(piece.fromMs);
  number(piece.toMs - piece.fromMs);
  number(piece.words.length);
  var time = piece.fromMs;
  for (final word in piece.words) {
    final text = utf8.encode(word.text);
    signed(word.startMs - time);
    signed(word.endMs - word.startMs);
    number(text.length);
    out.add(text);
    time = word.startMs;
  }
  final sum = zipCrc32Update(0, out.toBytes());
  for (var shift = 0; shift < 32; shift += 8) {
    out.addByte(sum >> shift & 0xff);
  }
  if (out.length > maxHeardPieceBytes) {
    throw ArgumentError.value(piece, 'piece', 'too many words');
  }
  return out.takeBytes();
}

/// The piece of audio file [file] in [bytes], or null when they are damaged,
/// of another version, or not about [fromMs] to [toMs]. That stretch is then
/// listened to again; nothing says what the bytes held.
HeardPiece? decodeHeardPiece(
  Uint8List bytes, {
  required int file,
  required int fromMs,
  required int toMs,
}) {
  final end = bytes.length - 4;
  if (end <= _mark.length || bytes.length > maxHeardPieceBytes) return null;
  for (var i = 0; i < _mark.length; i++) {
    if (bytes[i] != _mark[i]) return null;
  }
  if (bytes[_mark.length] != heardPieceVersion) return null;
  final sum = ByteData.sublistView(bytes).getUint32(end, Endian.little);
  if (zipCrc32Update(0, Uint8List.sublistView(bytes, 0, end)) != sum) {
    return null;
  }

  var at = _mark.length + 1;
  // -1 for "broken", which no number is.
  int number() {
    var value = 0;
    for (var shift = 0; shift < 35 && at < end; shift += 7) {
      final b = bytes[at++];
      value |= (b & 0x7f) << shift;
      if (b < 0x80) return value > _mostNumber ? -1 : value;
    }
    return -1;
  }

  int signed(int n) => n.isOdd ? -(n + 1) ~/ 2 : n ~/ 2;

  if (number() != fromMs || number() != toMs - fromMs) return null;
  final count = number();
  // A word takes three bytes or more.
  if (count < 0 || count > (end - at) ~/ 3) return null;
  final words = <HeardWord>[];
  var time = fromMs;
  for (var left = count; left > 0; left--) {
    final step = number();
    final length = number();
    final letters = number();
    if (step < 0 || length < 0 || letters < 0 || letters > end - at) {
      return null;
    }
    time += signed(step);
    final String text;
    try {
      text = utf8.decode(Uint8List.sublistView(bytes, at, at += letters));
    } on FormatException {
      return null; // Not told on: the error quotes the bytes.
    }
    words.add(HeardWord(text, time, time + signed(length)));
  }
  if (at != end) return null;
  return HeardPiece(file: file, fromMs: fromMs, toMs: toMs, words: words);
}
