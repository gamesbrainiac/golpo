/// Chapters of MP3 files: ID3v2.3 and ID3v2.4 `CHAP` frames, selected and
/// ordered by the `CTOC` table of contents when there is one.
library;

import 'dart:typed_data';

import 'byte_source.dart';
import 'raw_chapter.dart';

/// Most bytes of one `CHAP` or `CTOC` frame that are read. Chapter frames may
/// embed pictures; their title comes first, so the rest is not needed.
const int _maxChapterFrameBytes = 256 * 1024;

/// Largest whole tag read into memory to undo tag-level unsynchronisation
/// (ID3v2.3 only; other tags are walked frame by frame on the file).
const int _maxUnsyncTagBytes = 16 * 1024 * 1024;

/// Most frames looked at in one tag.
const int _maxFrames = 100000;

final class _Chap {
  const _Chap(this.id, this.startMs, this.title);

  final String id;
  final int startMs;
  final String title;
}

final class _Toc {
  const _Toc(this.id, this.topLevel, this.children);

  final String id;
  final bool topLevel;
  final List<String> children;
}

/// Chapters of the leading ID3v2 tag in [src]; none when there is no tag,
/// the tag is not version 2.3 or 2.4, or it has no `CHAP` frames.
///
/// When the tag has a table of contents, the chapters are the `CHAP` frames
/// it lists (the top-level table, with nested tables expanded), in its order;
/// otherwise every `CHAP` frame in tag order.
List<RawChapter> readId3Chapters(ByteSource src) {
  if (src.length < 10) return const [];
  final header = src.read(0, 10);
  if (header[0] != 0x49 || header[1] != 0x44 || header[2] != 0x33) {
    return const [];
  }
  final version = header[3];
  if (version != 3 && version != 4) return const [];
  final flags = header[5];
  final size = _syncsafe(header, 6);
  if (size < 0) throw const MalformedChapterData('bad ID3 tag size');
  final end = 10 + size;
  if (end > src.length) throw const MalformedChapterData('ID3 tag too long');

  final tagUnsync = flags & 0x80 != 0;
  ByteSource body = src;
  var start = 10;
  var limit = end;
  if (tagUnsync && version == 3) {
    // ID3v2.3 unsynchronises the whole tag after the header.
    if (size > _maxUnsyncTagBytes) return const [];
    body = MemoryByteSource(_resync(src.read(10, size)));
    start = 0;
    limit = body.length;
  }
  if (flags & 0x40 != 0) {
    // Extended header.
    final ext = body.read(start, 4);
    final extSize = version == 4 ? _syncsafe(ext, 0) : be32(ext, 0) + 4;
    if (extSize < 4 || extSize > limit - start) {
      throw const MalformedChapterData('bad ID3 extended header');
    }
    start += extSize;
  }

  final chaps = <_Chap>[];
  final tocs = <_Toc>[];
  for (final frame in _frames(
    body,
    start,
    limit,
    version,
    tagUnsync: tagUnsync && version == 4,
    maxBody: _maxChapterFrameBytes,
    wanted: const {'CHAP', 'CTOC'},
  )) {
    if (chaps.length >= maxChapters) break;
    final data = frame.data;
    if (data == null) continue;
    if (frame.id == 'CHAP') {
      final chap = _chap(data, version);
      if (chap != null) chaps.add(chap);
    } else {
      final toc = _toc(data);
      if (toc != null) tocs.add(toc);
    }
  }
  return _ordered(chaps, tocs);
}

List<RawChapter> _ordered(List<_Chap> chaps, List<_Toc> tocs) {
  RawChapter raw(_Chap c) => RawChapter(c.startMs, c.title);
  if (tocs.isEmpty) return [for (final c in chaps) raw(c)];
  final root = tocs.firstWhere((t) => t.topLevel, orElse: () => tocs.first);
  final byId = {for (final c in chaps) c.id: c};
  final tocById = {for (final t in tocs) t.id: t};
  final ordered = <RawChapter>[];
  final seen = <String>{};
  void expand(_Toc toc) {
    if (!seen.add('toc:${toc.id}')) return;
    for (final child in toc.children) {
      if (ordered.length >= maxChapters) return;
      final chap = byId[child];
      if (chap != null) {
        if (seen.add('chap:$child')) ordered.add(raw(chap));
      } else {
        final nested = tocById[child];
        if (nested != null) expand(nested);
      }
    }
  }

  expand(root);
  // A table of contents that names none of the chapters is ignored.
  return ordered.isEmpty ? [for (final c in chaps) raw(c)] : ordered;
}

/// `CHAP`: element id (NUL-terminated), start and end time in ms, start and
/// end byte offset, then sub-frames, of which `TIT2` is the title.
_Chap? _chap(Uint8List data, int version) {
  final idEnd = data.indexOf(0);
  if (idEnd < 0 || idEnd + 1 + 16 > data.length) return null;
  final id = decodeLatin1(Uint8List.sublistView(data, 0, idEnd));
  final startMs = be32(data, idEnd + 1);
  var title = '';
  final sub = MemoryByteSource(Uint8List.sublistView(data, idEnd + 17));
  try {
    for (final frame in _frames(
      sub,
      0,
      sub.length,
      version,
      tagUnsync: false,
      maxBody: maxTitleBytes + 1,
      wanted: const {'TIT2'},
    )) {
      final text = frame.data;
      if (text != null) {
        title = _text(text);
        break;
      }
    }
  } on MalformedChapterData {
    // A broken sub-frame leaves the chapter untitled.
  }
  return _Chap(id, startMs, title);
}

/// `CTOC`: element id, flags (bit 1: top level), entry count, child ids.
_Toc? _toc(Uint8List data) {
  final idEnd = data.indexOf(0);
  if (idEnd < 0 || idEnd + 3 > data.length) return null;
  final id = decodeLatin1(Uint8List.sublistView(data, 0, idEnd));
  final topLevel = data[idEnd + 1] & 0x02 != 0;
  final count = data[idEnd + 2];
  final children = <String>[];
  var at = idEnd + 3;
  for (var i = 0; i < count && at < data.length; i++) {
    var stop = data.indexOf(0, at);
    if (stop < 0) stop = data.length;
    children.add(decodeLatin1(Uint8List.sublistView(data, at, stop)));
    at = stop + 1;
  }
  return _Toc(id, topLevel, children);
}

/// A text frame body: encoding byte, then text up to the first terminator.
String _text(Uint8List data) {
  if (data.isEmpty) return '';
  final text = Uint8List.sublistView(data, 1);
  switch (data[0]) {
    case 0:
      return decodeLatin1(text);
    case 1:
      return decodeUtf16(text);
    case 2:
      return decodeUtf16(text);
    case 3:
      final end = text.indexOf(0);
      return decodeUtf8(end < 0 ? text : Uint8List.sublistView(text, 0, end));
    default:
      return '';
  }
}

final class _Frame {
  const _Frame(this.id, this.data);

  final String id;

  /// The frame body with frame-level encodings undone, or null when the
  /// frame is compressed or encrypted.
  final Uint8List? data;
}

/// Frames in [start, end) whose id is in [wanted]; other frames are skipped
/// without being read. Walking stops at padding or at a frame header that
/// is not valid.
Iterable<_Frame> _frames(
  ByteSource src,
  int start,
  int end,
  int version, {
  required bool tagUnsync,
  required int maxBody,
  required Set<String> wanted,
}) sync* {
  var pos = start;
  var count = 0;
  while (pos + 10 <= end && count++ < _maxFrames) {
    final head = src.read(pos, 10);
    if (!_isFrameId(head, 0)) return;
    final id = fourCc(head, 0);
    final size = _frameSize(src, head, pos, end, version);
    if (size < 0 || size > end - pos - 10) return;
    final next = pos + 10 + size;
    if (wanted.contains(id)) {
      yield _Frame(
        id,
        _frameData(
          src.read(pos + 10, size < maxBody ? size : maxBody),
          head[9],
          version,
          tagUnsync: tagUnsync,
        ),
      );
    }
    pos = next;
  }
}

/// The frame size from the header at [pos]. ID3v2.4 sizes are syncsafe, but
/// some writers store plain integers; the plain value is used when only it
/// lands on a valid next frame (or the end or padding).
int _frameSize(ByteSource src, Uint8List head, int pos, int end, int ver) {
  final plain = be32(head, 4);
  if (ver == 3) return plain;
  final safe = _syncsafe(head, 4);
  if (safe == plain) return safe;
  if (safe >= 0 && _landsOnFrame(src, pos + 10 + safe, end)) return safe;
  if (_landsOnFrame(src, pos + 10 + plain, end)) return plain;
  return safe;
}

/// Whether [at] is the end of the tag, padding, or a frame header whose id is
/// valid and whose size (read either way) fits in the tag.
bool _landsOnFrame(ByteSource src, int at, int end) {
  if (at < 0 || at > end) return false;
  if (at + 10 > end) return true;
  final head = src.read(at, 10);
  if (head[0] == 0) return true;
  if (!_isFrameId(head, 0)) return false;
  final room = end - at - 10;
  final safe = _syncsafe(head, 4);
  return (safe >= 0 && safe <= room) || be32(head, 4) <= room;
}

bool _isFrameId(Uint8List b, int at) {
  for (var i = at; i < at + 4; i++) {
    final c = b[i];
    final upper = c >= 0x41 && c <= 0x5A;
    final digit = c >= 0x30 && c <= 0x39;
    if (!upper && !digit) return false;
  }
  return true;
}

Uint8List? _frameData(
  Uint8List raw,
  int format,
  int version, {
  required bool tagUnsync,
}) {
  var data = raw;
  if (version == 3) {
    if (format & 0xC0 != 0) return null; // Compressed or encrypted.
    if (format & 0x20 != 0) {
      if (data.isEmpty) return null;
      data = Uint8List.sublistView(data, 1); // Group id.
    }
    return data;
  }
  if (format & 0x0C != 0) return null; // Compressed or encrypted.
  var skip = 0;
  if (format & 0x40 != 0) skip += 1; // Group id.
  if (format & 0x01 != 0) skip += 4; // Data length indicator.
  if (skip > data.length) return null;
  data = Uint8List.sublistView(data, skip);
  if (tagUnsync || format & 0x02 != 0) data = _resync(data);
  return data;
}

/// Undoes unsynchronisation: every 0xFF 0x00 pair becomes 0xFF.
Uint8List _resync(Uint8List bytes) {
  final out = BytesBuilder(copy: false);
  var from = 0;
  for (var i = 0; i + 1 < bytes.length; i++) {
    if (bytes[i] == 0xFF && bytes[i + 1] == 0x00) {
      out.add(Uint8List.sublistView(bytes, from, i + 1));
      from = i + 2;
      i++;
    }
  }
  if (from < bytes.length) out.add(Uint8List.sublistView(bytes, from));
  return out.takeBytes();
}

/// A 28-bit syncsafe integer at [at], or -1 when a byte has its top bit set.
int _syncsafe(Uint8List b, int at) {
  for (var i = at; i < at + 4; i++) {
    if (b[i] & 0x80 != 0) return -1;
  }
  return (b[at] << 21) | (b[at + 1] << 14) | (b[at + 2] << 7) | b[at + 3];
}
