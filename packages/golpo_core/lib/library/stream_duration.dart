/// Duration of raw frame streams (MP3 and ADTS AAC) from their headers.
///
/// The tag package's MP3 duration is unreliable and it cannot read raw ADTS
/// AAC at all, so these two formats are measured here. Both read through a
/// small sliding window, never the whole file.
library;

import 'dart:io';
import 'dart:typed_data';

/// Sliding window over a [RandomAccessFile].
final class _Window {
  _Window(this._file) : length = _file.lengthSync();

  static const int _size = 64 * 1024;

  final RandomAccessFile _file;
  final int length;
  final Uint8List _buffer = Uint8List(_size);
  int _start = 0;
  int _filled = 0;

  /// Byte at [position], or -1 beyond the end of the file.
  int at(int position) {
    if (position < 0 || position >= length) return -1;
    if (position < _start || position >= _start + _filled) {
      _file.setPositionSync(position);
      _start = position;
      _filled = _file.readIntoSync(_buffer);
      if (_filled == 0) return -1;
    }
    return _buffer[position - _start];
  }

  int u32(int position) {
    final a = at(position);
    final b = at(position + 1);
    final c = at(position + 2);
    final d = at(position + 3);
    if (a < 0 || b < 0 || c < 0 || d < 0) return -1;
    return (a << 24) | (b << 16) | (c << 8) | d;
  }

  String ascii4(int position) {
    final codes = [for (var i = 0; i < 4; i++) at(position + i)];
    if (codes.any((c) => c < 0)) return '';
    return String.fromCharCodes(codes);
  }
}

/// Size of a leading ID3v2 tag including its header, or 0 when there is none.
int _id3v2Size(_Window w) {
  if (w.at(0) != 0x49 || w.at(1) != 0x44 || w.at(2) != 0x33) return 0;
  final flags = w.at(5);
  final b = [w.at(6), w.at(7), w.at(8), w.at(9)];
  if (b.any((v) => v < 0 || v > 0x7F)) return 0;
  final size = (b[0] << 21) | (b[1] << 14) | (b[2] << 7) | b[3];
  return 10 + size + ((flags & 0x10) != 0 ? 10 : 0);
}

/// How many bytes ahead of an expected frame start to search for a new sync
/// after a damaged frame.
const int _resyncBytes = 4096;

// ---------------------------------------------------------------------------
// MP3

const List<int> _mp3BitratesV1L1 = [
  0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448, //
];
const List<int> _mp3BitratesV1L2 = [
  0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, //
];
const List<int> _mp3BitratesV1L3 = [
  0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, //
];
const List<int> _mp3BitratesV2L1 = [
  0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256, //
];
const List<int> _mp3BitratesV2L23 = [
  0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, //
];

final class _Mp3Frame {
  _Mp3Frame(
    this.length,
    this.samples,
    this.sampleRate,
    this.isV1,
    this.mono,
    this.layer3,
    this.crc,
  );

  final int length;
  final int samples;
  final int sampleRate;
  final bool isV1;
  final bool mono;
  final bool layer3;
  final bool crc;
}

_Mp3Frame? _mp3Header(_Window w, int pos) {
  final b0 = w.at(pos);
  final b1 = w.at(pos + 1);
  final b2 = w.at(pos + 2);
  final b3 = w.at(pos + 3);
  if (b0 != 0xFF || b1 < 0 || (b1 & 0xE0) != 0xE0 || b2 < 0 || b3 < 0) {
    return null;
  }
  final versionBits = (b1 >> 3) & 3; // 0 = 2.5, 2 = 2, 3 = 1
  final layerBits = (b1 >> 1) & 3; // 1 = III, 2 = II, 3 = I
  if (versionBits == 1 || layerBits == 0) return null;
  final bitrateIndex = (b2 >> 4) & 0xF;
  final rateIndex = (b2 >> 2) & 3;
  if (bitrateIndex == 0 || bitrateIndex == 15 || rateIndex == 3) return null;
  final isV1 = versionBits == 3;
  final layer = 4 - layerBits; // 1, 2 or 3
  final table = isV1
      ? switch (layer) {
          1 => _mp3BitratesV1L1,
          2 => _mp3BitratesV1L2,
          _ => _mp3BitratesV1L3,
        }
      : (layer == 1 ? _mp3BitratesV2L1 : _mp3BitratesV2L23);
  final bitrate = table[bitrateIndex] * 1000;
  final baseRate = const [44100, 48000, 32000][rateIndex];
  final sampleRate = isV1
      ? baseRate
      : (versionBits == 2 ? baseRate ~/ 2 : baseRate ~/ 4);
  final padding = (b2 >> 1) & 1;
  final int samples;
  final int length;
  if (layer == 1) {
    samples = 384;
    length = (12 * bitrate ~/ sampleRate + padding) * 4;
  } else if (layer == 2 || isV1) {
    samples = 1152;
    length = 144 * bitrate ~/ sampleRate + padding;
  } else {
    samples = 576;
    length = 72 * bitrate ~/ sampleRate + padding;
  }
  return _Mp3Frame(
    length,
    samples,
    sampleRate,
    isV1,
    ((b3 >> 6) & 3) == 3,
    layer == 3,
    (b1 & 1) == 0,
  );
}

/// A header at [pos] that is followed by another valid header (or the end of
/// the audio), to avoid false syncs inside tag or image data.
_Mp3Frame? _confirmedMp3Header(_Window w, int pos, int end) {
  final frame = _mp3Header(w, pos);
  if (frame == null || pos + frame.length > end) return null;
  final next = pos + frame.length;
  if (end - next < 4) return frame;
  return _mp3Header(w, next) == null ? null : frame;
}

/// Duration of an MP3 stream, or null when no MPEG audio frame is found.
///
/// A Xing, Info or VBRI header's frame count is used when present. Otherwise
/// every frame header is walked, which is exact for CBR and VBR alike.
Duration? mp3Duration(RandomAccessFile file) {
  final w = _Window(file);
  var start = _id3v2Size(w);
  var end = w.length;
  if (end >= 128 && w.ascii4(end - 128).startsWith('TAG')) end -= 128;

  _Mp3Frame? first;
  final searchLimit = start + 1024 * 1024;
  while (start < end - 4 && start < searchLimit) {
    first = _confirmedMp3Header(w, start, end);
    if (first != null) break;
    start++;
  }
  if (first == null) return null;

  final sideInfo = first.isV1 ? (first.mono ? 17 : 32) : (first.mono ? 9 : 17);
  final xingAt = start + 4 + (first.crc ? 2 : 0) + sideInfo;
  final tag = first.layer3 ? w.ascii4(xingAt) : '';
  if (tag == 'Xing' || tag == 'Info') {
    final flags = w.u32(xingAt + 4);
    final frames = w.u32(xingAt + 8);
    if (flags >= 0 && (flags & 1) != 0 && frames > 0) {
      var samples = frames * first.samples;
      // The LAME tag follows the optional Xing fields; its encoder delay and
      // end padding are not audible, so the playable length excludes them.
      var lameAt = xingAt + 8;
      if ((flags & 1) != 0) lameAt += 4;
      if ((flags & 2) != 0) lameAt += 4;
      if ((flags & 4) != 0) lameAt += 100;
      if ((flags & 8) != 0) lameAt += 4;
      final encoder = w.ascii4(lameAt);
      if (encoder == 'LAME' || encoder == 'Lavf' || encoder == 'Lavc') {
        final b0 = w.at(lameAt + 21);
        final b1 = w.at(lameAt + 22);
        final b2 = w.at(lameAt + 23);
        if (b0 >= 0 && b1 >= 0 && b2 >= 0) {
          final delay = (b0 << 4) | (b1 >> 4);
          final padding = ((b1 & 0xF) << 8) | b2;
          if (delay + padding < samples) samples -= delay + padding;
        }
      }
      return _samplesToDuration(samples, first.sampleRate);
    }
  }
  if (first.layer3 && w.ascii4(start + 4 + 32) == 'VBRI') {
    final frames = w.u32(start + 4 + 32 + 14);
    if (frames > 0) {
      return _samplesToDuration(frames * first.samples, first.sampleRate);
    }
  }

  var micros = 0.0;
  var count = 0;
  var pos = start;
  while (pos < end - 4) {
    var frame = _mp3Header(w, pos);
    if (frame == null || pos + frame.length > end) {
      // Damaged or foreign bytes: look for the next real frame nearby.
      _Mp3Frame? found;
      var probe = pos + 1;
      for (; probe < pos + _resyncBytes && probe < end - 4; probe++) {
        found = _confirmedMp3Header(w, probe, end);
        if (found != null) break;
      }
      if (found == null) break;
      frame = found;
      pos = probe;
    }
    micros += frame.samples * 1000000 / frame.sampleRate;
    count++;
    pos += frame.length;
  }
  if (count == 0) return null;
  return Duration(microseconds: micros.round());
}

// ---------------------------------------------------------------------------
// ADTS AAC

const List<int> _adtsRates = [
  96000, 88200, 64000, 48000, 44100, 32000, 24000, //
  22050, 16000, 12000, 11025, 8000, 7350,
];

final class _AdtsFrame {
  _AdtsFrame(this.length, this.samples, this.sampleRate);

  final int length;
  final int samples;
  final int sampleRate;
}

_AdtsFrame? _adtsHeader(_Window w, int pos) {
  final b0 = w.at(pos);
  final b1 = w.at(pos + 1);
  final b2 = w.at(pos + 2);
  final b3 = w.at(pos + 3);
  final b4 = w.at(pos + 4);
  final b5 = w.at(pos + 5);
  final b6 = w.at(pos + 6);
  if (b0 != 0xFF || b1 < 0 || (b1 & 0xF6) != 0xF0 || b6 < 0) return null;
  final rateIndex = (b2 >> 2) & 0xF;
  if (rateIndex >= _adtsRates.length) return null;
  final length = ((b3 & 3) << 11) | (b4 << 3) | (b5 >> 5);
  final headerSize = (b1 & 1) == 1 ? 7 : 9;
  if (length < headerSize) return null;
  final blocks = (b6 & 3) + 1;
  return _AdtsFrame(length, 1024 * blocks, _adtsRates[rateIndex]);
}

/// Duration of a raw ADTS AAC stream, or null when no ADTS frame is found.
Duration? adtsDuration(RandomAccessFile file) {
  final w = _Window(file);
  final end = w.length;
  var start = _id3v2Size(w);
  _AdtsFrame? first;
  final searchLimit = start + 64 * 1024;
  while (start < end - 7 && start < searchLimit) {
    final candidate = _adtsHeader(w, start);
    if (candidate != null) {
      final next = start + candidate.length;
      if (next + 7 > end || _adtsHeader(w, next) != null) {
        first = candidate;
        break;
      }
    }
    start++;
  }
  if (first == null) return null;

  var micros = 0.0;
  var count = 0;
  var pos = start;
  while (pos + 7 <= end) {
    final frame = _adtsHeader(w, pos);
    if (frame == null || pos + frame.length > end) break;
    micros += frame.samples * 1000000 / frame.sampleRate;
    count++;
    pos += frame.length;
  }
  if (count == 0) return null;
  return Duration(microseconds: micros.round());
}

Duration _samplesToDuration(int samples, int sampleRate) =>
    Duration(microseconds: (samples * 1000000 / sampleRate).round());
