/// Chapters stored as Vorbis comments (`CHAPTER001=00:00:00.000`,
/// `CHAPTER001NAME=Title`) in FLAC `VORBIS_COMMENT` blocks and in the
/// `OpusTags` packet of Ogg Opus files.
library;

import 'dart:typed_data';

import 'byte_source.dart';
import 'raw_chapter.dart';

/// Most comments looked at in one comment block.
const int _maxComments = 100000;

/// Most FLAC metadata blocks looked at.
const int _maxFlacBlocks = 10000;

/// Most Ogg pages walked to find the end of the comment packet.
const int _maxOggPages = 100000;

/// Most segments of the comment packet tracked (about 64 MB of comments).
const int _maxSpans = 256 * 1024;

/// Longest comment that is read to see whether it is a chapter comment.
/// Longer comments (pictures, lyrics) are skipped unread.
const int _maxChapterComment = 16 + maxTitleBytes;

/// A sequential reader over byte spans of a [ByteSource].
final class _Spans {
  _Spans(this._src, this._spans);

  final ByteSource _src;

  /// (offset, length) pairs, in order.
  final List<(int, int)> _spans;
  int _span = 0;
  int _within = 0;

  Uint8List take(int count) {
    final out = BytesBuilder(copy: false);
    var left = count;
    while (left > 0) {
      final (offset, length) = _current();
      final n = left < length - _within ? left : length - _within;
      out.add(_src.read(offset + _within, n));
      _advance(n);
      left -= n;
    }
    return out.takeBytes();
  }

  void skip(int count) {
    var left = count;
    while (left > 0) {
      final (_, length) = _current();
      final n = left < length - _within ? left : length - _within;
      _advance(n);
      left -= n;
    }
  }

  (int, int) _current() {
    while (_span < _spans.length && _within >= _spans[_span].$2) {
      _span++;
      _within = 0;
    }
    if (_span >= _spans.length) {
      throw const MalformedChapterData('comment block ends early');
    }
    return _spans[_span];
  }

  void _advance(int n) => _within += n;
}

/// Chapters from the `VORBIS_COMMENT` block of the FLAC file in [src].
List<RawChapter> readFlacChapters(ByteSource src) {
  var pos = _skipId3(src);
  if (pos + 4 > src.length) return const [];
  final magic = src.read(pos, 4);
  if (fourCc(magic, 0) != 'fLaC') return const [];
  pos += 4;
  for (var i = 0; i < _maxFlacBlocks && pos + 4 <= src.length; i++) {
    final head = src.read(pos, 4);
    final last = head[0] & 0x80 != 0;
    final type = head[0] & 0x7F;
    final length = (head[1] << 16) | (head[2] << 8) | head[3];
    if (length > src.length - pos - 4) {
      throw const MalformedChapterData('FLAC block runs past the end');
    }
    if (type == 4) {
      return _comments(_Spans(src, [(pos + 4, length)]));
    }
    if (last) break;
    pos += 4 + length;
  }
  return const [];
}

/// Offset just after a leading ID3v2 tag, or 0 when there is none.
int _skipId3(ByteSource src) {
  if (src.length < 10) return 0;
  final h = src.read(0, 10);
  if (h[0] != 0x49 || h[1] != 0x44 || h[2] != 0x33) return 0;
  var size = 0;
  for (var i = 6; i < 10; i++) {
    if (h[i] & 0x80 != 0) return 0;
    size = (size << 7) | h[i];
  }
  return 10 + size + (h[5] & 0x10 != 0 ? 10 : 0);
}

/// Chapters from the `OpusTags` packet (the second packet of the first
/// logical stream) of the Ogg Opus file in [src]. The packet may span pages;
/// only the page headers are read to find it.
List<RawChapter> readOpusChapters(ByteSource src) {
  final spans = <(int, int)>[];
  int? serial;
  var packet = 0;
  var pos = 0;
  var done = false;
  for (var page = 0; page < _maxOggPages && !done; page++) {
    if (pos + 27 > src.length) break;
    final head = src.read(pos, 27);
    if (fourCc(head, 0) != 'OggS' || head[4] != 0) {
      throw const MalformedChapterData('not an Ogg page');
    }
    final pageSerial = le32(head, 14);
    final segments = head[26];
    final table = src.read(pos + 27, segments);
    var data = pos + 27 + segments;
    serial ??= pageSerial;
    var bodySize = 0;
    for (final s in table) {
      bodySize += s;
    }
    if (data + bodySize > src.length) {
      throw const MalformedChapterData('Ogg page runs past the end');
    }
    if (pageSerial == serial) {
      for (final s in table) {
        if (packet == 1 && s > 0) {
          if (spans.length >= _maxSpans) return const [];
          spans.add((data, s));
        }
        data += s;
        if (s < 255) {
          if (packet == 1) {
            done = true;
            break;
          }
          packet++;
        }
      }
    }
    pos += 27 + segments + bodySize;
  }
  if (!done) return const [];
  final reader = _Spans(src, spans);
  if (String.fromCharCodes(reader.take(8)) != 'OpusTags') return const [];
  return _comments(reader);
}

/// Reads a Vorbis comment list (vendor string, then length-prefixed
/// `KEY=value` comments) and returns its chapter comments in index order.
List<RawChapter> _comments(_Spans r) {
  r.skip(le32(r.take(4), 0));
  final count = le32(r.take(4), 0);
  final times = <int, int>{};
  final names = <int, String>{};
  for (var i = 0; i < count && i < _maxComments; i++) {
    final length = le32(r.take(4), 0);
    if (length > _maxChapterComment) {
      r.skip(length);
      continue;
    }
    final comment = decodeUtf8(r.take(length));
    final match = _chapterKey.firstMatch(comment);
    if (match == null) continue;
    final index = int.parse(match.group(1)!);
    final value = comment.substring(match.end);
    if (match.group(2) != null) {
      names[index] = value;
    } else {
      final ms = parseChapterTime(value);
      if (ms != null) times[index] = ms;
    }
    if (times.length > maxChapters) break;
  }
  final indexes = times.keys.toList()..sort();
  return [
    for (final i in indexes.take(maxChapters))
      RawChapter(times[i]!, names[i] ?? ''),
  ];
}

final _chapterKey = RegExp(r'^CHAPTER(\d{1,6})(NAME)?=', caseSensitive: false);

final _time = RegExp(r'^(\d{1,6}):(\d{1,2}):(\d{1,2})(?:[.,](\d{1,9}))?$');

/// Milliseconds of a chapter time `HH:MM:SS.mmm` (the fraction is optional
/// and may have any number of digits up to nine), or null when malformed.
int? parseChapterTime(String value) {
  final m = _time.firstMatch(value.trim());
  if (m == null) return null;
  final minutes = int.parse(m.group(2)!);
  final seconds = int.parse(m.group(3)!);
  if (minutes > 59 || seconds > 59) return null;
  final fraction = (m.group(4) ?? '').padRight(3, '0').substring(0, 3);
  return ((int.parse(m.group(1)!) * 60 + minutes) * 60 + seconds) * 1000 +
      int.parse(fraction);
}
