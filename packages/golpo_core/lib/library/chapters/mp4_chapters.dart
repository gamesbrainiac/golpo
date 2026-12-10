/// Chapters of MP4 files (m4a, m4b): the QuickTime chapter text track and
/// the Nero `chpl` atom.
library;

import 'dart:typed_data';

import 'byte_source.dart';
import 'raw_chapter.dart';

/// Most atoms looked at on one level of the box tree.
const int _maxAtomsPerLevel = 10000;

/// Largest table atom (stts, stsc, stsz, stco, co64) read for the chapter
/// track. A chapter track of [maxChapters] samples needs well under 1 MB.
const int _maxTableBytes = 1024 * 1024;

final class _Atom {
  const _Atom(this.type, this.offset, this.headerSize, this.size);

  final String type;
  final int offset;
  final int headerSize;
  final int size;

  int get bodyOffset => offset + headerSize;
  int get bodySize => size - headerSize;
  int get end => offset + size;
}

/// The child atoms of the byte range [start, end), checked against the range:
/// 64-bit sizes are supported, a size of 0 runs to [end], and a size that is
/// too small or runs past [end] stops the walk with [MalformedChapterData].
Iterable<_Atom> _atoms(ByteSource src, int start, int end) sync* {
  var offset = start;
  var count = 0;
  while (offset + 8 <= end) {
    if (++count > _maxAtomsPerLevel) {
      throw const MalformedChapterData('too many atoms');
    }
    final head = src.read(offset, 8);
    var size = be32(head, 0);
    final type = fourCc(head, 4);
    var headerSize = 8;
    if (size == 1) {
      if (offset + 16 > end) throw const MalformedChapterData('short atom');
      size = be64(src.read(offset + 8, 8), 0);
      headerSize = 16;
    } else if (size == 0) {
      size = end - offset;
    }
    if (size < headerSize || size > end - offset) {
      throw MalformedChapterData('atom $type has bad size $size');
    }
    yield _Atom(type, offset, headerSize, size);
    offset += size;
  }
}

_Atom? _child(ByteSource src, _Atom parent, String type) {
  for (final atom in _atoms(src, parent.bodyOffset, parent.end)) {
    if (atom.type == type) return atom;
  }
  return null;
}

Uint8List _body(ByteSource src, _Atom atom, {int max = 4096}) {
  if (atom.bodySize > max) {
    throw MalformedChapterData('atom ${atom.type} is too large');
  }
  return src.read(atom.bodyOffset, atom.bodySize);
}

/// What the chapter search needs from one `trak`.
final class _Track {
  int? id;
  String? handler;
  int? timescale;
  final List<int> chapterRefs = [];
  _Atom? stbl;
}

_Track _track(ByteSource src, _Atom trak) {
  final track = _Track();
  for (final atom in _atoms(src, trak.bodyOffset, trak.end)) {
    switch (atom.type) {
      case 'tkhd':
        final b = _body(src, atom);
        final idAt = b.isNotEmpty && b[0] == 1 ? 20 : 12;
        if (b.length >= idAt + 4) track.id = be32(b, idAt);
      case 'tref':
        for (final ref in _atoms(src, atom.bodyOffset, atom.end)) {
          if (ref.type != 'chap') continue;
          final b = _body(src, ref);
          for (var i = 0; i + 4 <= b.length; i += 4) {
            track.chapterRefs.add(be32(b, i));
          }
        }
      case 'mdia':
        for (final m in _atoms(src, atom.bodyOffset, atom.end)) {
          switch (m.type) {
            case 'mdhd':
              final b = _body(src, m);
              final at = b.isNotEmpty && b[0] == 1 ? 20 : 12;
              if (b.length >= at + 4) track.timescale = be32(b, at);
            case 'hdlr':
              final b = _body(src, m);
              if (b.length >= 12) track.handler = fourCc(b, 8);
            case 'minf':
              track.stbl = _child(src, m, 'stbl');
          }
        }
    }
  }
  return track;
}

/// Chapters of the MP4 file in [src]: the QuickTime chapter track when the
/// file has one with usable entries, else the Nero `chpl` list, else none.
List<RawChapter> readMp4Chapters(ByteSource src) {
  _Atom? moov;
  for (final atom in _atoms(src, 0, src.length)) {
    if (atom.type == 'moov') {
      moov = atom;
      break;
    }
  }
  if (moov == null) return const [];

  final tracks = <_Track>[];
  _Atom? chpl;
  for (final atom in _atoms(src, moov.bodyOffset, moov.end)) {
    if (atom.type == 'trak') {
      tracks.add(_track(src, atom));
    } else if (atom.type == 'udta') {
      chpl ??= _child(src, atom, 'chpl');
    }
  }

  final fromTrack = _chapterTrack(src, tracks);
  if (fromTrack.isNotEmpty) return fromTrack;
  return chpl == null ? const [] : _chpl(src, chpl);
}

List<RawChapter> _chapterTrack(ByteSource src, List<_Track> tracks) {
  // Prefer the reference from an audio track; any referencing track will do.
  final referencing = [
    ...tracks.where((t) => t.handler == 'soun'),
    ...tracks.where((t) => t.handler != 'soun'),
  ].where((t) => t.chapterRefs.isNotEmpty);
  for (final from in referencing) {
    for (final id in from.chapterRefs) {
      for (final t in tracks) {
        if (t.id != id || (t.handler != 'text' && t.handler != 'sbtl')) {
          continue;
        }
        final chapters = _textTrack(src, t);
        if (chapters.isNotEmpty) return chapters;
      }
    }
  }
  return const [];
}

/// Chapters from the samples of a text track: each sample is one chapter,
/// starting at the sum of the earlier sample durations.
List<RawChapter> _textTrack(ByteSource src, _Track track) {
  final stbl = track.stbl;
  final timescale = track.timescale;
  if (stbl == null || timescale == null || timescale == 0) return const [];
  Uint8List? stts, stsc, stsz, stco;
  var co64 = false;
  for (final atom in _atoms(src, stbl.bodyOffset, stbl.end)) {
    switch (atom.type) {
      case 'stts':
        stts = _body(src, atom, max: _maxTableBytes);
      case 'stsc':
        stsc = _body(src, atom, max: _maxTableBytes);
      case 'stsz':
        stsz = _body(src, atom, max: _maxTableBytes);
      case 'stco':
        stco = _body(src, atom, max: _maxTableBytes);
      case 'co64':
        stco = _body(src, atom, max: _maxTableBytes);
        co64 = true;
    }
  }
  if (stts == null || stsc == null || stsz == null || stco == null) {
    return const [];
  }

  // Sample start times from the time-to-sample table.
  final starts = <int>[];
  var time = 0;
  final sttsCount = _entryCount(stts, 8);
  for (var e = 0; e < sttsCount && starts.length < maxChapters; e++) {
    final count = be32(stts, 8 + e * 8);
    final delta = be32(stts, 12 + e * 8);
    for (var i = 0; i < count && starts.length < maxChapters; i++) {
      starts.add(time);
      time += delta;
    }
  }

  // Sample sizes.
  if (stsz.length < 12) return const [];
  final uniformSize = be32(stsz, 4);
  final sizeCount = be32(stsz, 8);
  int sampleSize(int i) {
    if (uniformSize != 0) return uniformSize;
    if (i >= sizeCount || 12 + i * 4 + 4 > stsz!.length) return -1;
    return be32(stsz, 12 + i * 4);
  }

  // Chunk offsets.
  final chunkCount = _entryCount(stco, co64 ? 8 : 4);
  int chunkOffset(int i) =>
      co64 ? be64(stco!, 8 + i * 8) : be32(stco!, 8 + i * 4);

  // Sample-to-chunk runs: (first chunk, samples per chunk), 1-based chunks.
  final runs = _entryCount(stsc, 12);

  final chapters = <RawChapter>[];
  var sample = 0;
  for (var r = 0; r < runs && sample < starts.length; r++) {
    final firstChunk = be32(stsc, 8 + r * 12) - 1;
    final perChunk = be32(stsc, 12 + r * 12);
    final nextFirst = r + 1 < runs
        ? be32(stsc, 8 + (r + 1) * 12) - 1
        : chunkCount;
    if (firstChunk < 0 || perChunk <= 0 || nextFirst > chunkCount) break;
    for (var c = firstChunk; c < nextFirst && sample < starts.length; c++) {
      var offset = chunkOffset(c);
      if (offset < 0) return chapters;
      for (var s = 0; s < perChunk && sample < starts.length; s++) {
        final size = sampleSize(sample);
        if (size < 0) return chapters;
        final ms = unitsToMs(starts[sample], timescale);
        if (ms < 0) return chapters;
        chapters.add(RawChapter(ms, _sampleText(src, offset, size)));
        offset += size;
        sample++;
      }
    }
  }
  return chapters;
}

/// Number of table entries of [entrySize] bytes after the 8-byte table
/// header (version, flags, count), bounded by the bytes actually present.
int _entryCount(Uint8List table, int entrySize) {
  if (table.length < 8) return 0;
  final declared = be32(table, 4);
  final present = (table.length - 8) ~/ entrySize;
  return declared < present ? declared : present;
}

/// The text of a QuickTime text sample: a 16-bit length, then UTF-8 or
/// UTF-16 (with a byte order mark) text. Unreadable samples give ''.
String _sampleText(ByteSource src, int offset, int size) {
  if (size < 2) return '';
  final head = src.read(offset, 2);
  var length = be16(head, 0);
  if (length > size - 2) length = size - 2;
  if (length > maxTitleBytes) length = maxTitleBytes;
  final text = src.read(offset + 2, length);
  if (text.length >= 2 &&
      ((text[0] == 0xFE && text[1] == 0xFF) ||
          (text[0] == 0xFF && text[1] == 0xFE))) {
    return decodeUtf16(text);
  }
  return decodeUtf8(text);
}

/// Nero chapter list: version, flags, (4 reserved bytes when version > 0),
/// an 8-bit count, then per chapter a 64-bit start in 100 ns units, an 8-bit
/// title length and the UTF-8 title.
List<RawChapter> _chpl(ByteSource src, _Atom atom) {
  final b = _body(src, atom, max: 256 * (8 + 1 + 255) + 16);
  if (b.length < 5) return const [];
  var at = b[0] > 0 ? 8 : 4;
  if (at >= b.length) return const [];
  final count = b[at++];
  final chapters = <RawChapter>[];
  for (var i = 0; i < count; i++) {
    if (at + 9 > b.length) break;
    final start = be64(b, at);
    final length = b[at + 8];
    at += 9;
    if (at + length > b.length) break;
    final ms = unitsToMs(start, 10000000);
    if (ms < 0) break;
    chapters.add(
      RawChapter(ms, decodeUtf8(Uint8List.sublistView(b, at, at + length))),
    );
    at += length;
  }
  return chapters;
}
