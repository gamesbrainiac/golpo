/// The narrator, series and ISBN of an MP4 file (m4b, m4a), which the tag
/// package does not report. Reads only the `ilst` list below
/// `moov/udta/meta` through bounded random access.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'chapters/byte_source.dart';

/// What [readMp4TextTags] found. Every value is null when the file has none.
final class Mp4TextTags {
  const Mp4TextTags({this.narrator, this.series, this.seriesNumber, this.isbn});

  final String? narrator;
  final String? series;
  final String? seriesNumber;
  final String? isbn;
}

const int _maxAtomsPerLevel = 10000;
const int _maxItemBytes = 4096;

final class _Atom {
  const _Atom(this.type, this.bodyOffset, this.end);

  final String type;
  final int bodyOffset;
  final int end;
}

Iterable<_Atom> _atoms(ByteSource src, int start, int end) sync* {
  var offset = start;
  var count = 0;
  while (offset + 8 <= end) {
    if (++count > _maxAtomsPerLevel) {
      throw const MalformedChapterData('too many atoms');
    }
    final head = src.read(offset, 8);
    var size = be32(head, 0);
    var headerSize = 8;
    if (size == 1) {
      if (offset + 16 > end) throw const MalformedChapterData('short atom');
      size = be64(src.read(offset + 8, 8), 0);
      headerSize = 16;
    } else if (size == 0) {
      size = end - offset;
    }
    if (size < headerSize || size > end - offset) {
      throw const MalformedChapterData('bad atom size');
    }
    yield _Atom(fourCc(head, 4), offset + headerSize, offset + size);
    offset += size;
  }
}

_Atom? _child(ByteSource src, int start, int end, String type) {
  for (final atom in _atoms(src, start, end)) {
    if (atom.type == type) return atom;
  }
  return null;
}

/// The narrator, series, series number and ISBN tags of the MP4 file in
/// [src]. A file that cannot be walked gives what was found so far, never an
/// error.
Mp4TextTags readMp4TextTags(ByteSource src) {
  final values = <String, String>{};
  try {
    final moov = _child(src, 0, src.length, 'moov');
    final udta = moov == null
        ? null
        : _child(src, moov.bodyOffset, moov.end, 'udta');
    // `meta` starts with a version and flags word before its children.
    final meta = udta == null
        ? null
        : _child(src, udta.bodyOffset, udta.end, 'meta');
    final ilst = meta == null || meta.bodyOffset + 4 > meta.end
        ? null
        : _child(src, meta.bodyOffset + 4, meta.end, 'ilst');
    if (ilst != null) {
      for (final item in _atoms(src, ilst.bodyOffset, ilst.end)) {
        final key = item.type == '----' ? _freeformKey(src, item) : item.type;
        if (key == null || values.containsKey(key)) continue;
        final text = _dataText(src, item);
        if (text != null) values[key] = text;
      }
    }
  } on MalformedChapterData {
    // Keep what was read before the damage.
  }
  String? pick(List<String> keys) {
    for (final key in keys) {
      final value = values[key];
      if (value != null) return value;
    }
    return null;
  }

  return Mp4TextTags(
    narrator: pick(['\u00A9nrt', 'narrator', '\u00A9wrt']),
    series: pick(['series', '\u00A9mvn']),
    seriesNumber: pick([
      'series-part',
      'series_part',
      'seriespart',
      'series-number',
      '\u00A9mvi',
    ]),
    isbn: pick(['isbn']),
  );
}

/// The lower-case name of a freeform (`----`) item, for the ones this file
/// reads; null for any other.
String? _freeformKey(ByteSource src, _Atom item) {
  for (final child in _atoms(src, item.bodyOffset, item.end)) {
    if (child.type != 'name') continue;
    final size = child.end - child.bodyOffset;
    if (size <= 4 || size > 64) return null;
    final bytes = src.read(child.bodyOffset + 4, size - 4);
    final name = utf8.decode(bytes, allowMalformed: true).toLowerCase().trim();
    return const {
          'series',
          'series-part',
          'series_part',
          'seriespart',
          'series-number',
          'isbn',
          'narrator',
        }.contains(name)
        ? name
        : null;
  }
  return null;
}

/// The text of the first `data` atom of [item]; null when it is empty, too
/// large or neither text nor an integer.
String? _dataText(ByteSource src, _Atom item) {
  final data = _child(src, item.bodyOffset, item.end, 'data');
  if (data == null) return null;
  final size = data.end - data.bodyOffset;
  if (size <= 8 || size > _maxItemBytes) return null;
  final body = src.read(data.bodyOffset, size);
  final type = be32(body, 0) & 0xFFFFFF;
  final payload = Uint8List.sublistView(body, 8);
  if (type == 21) {
    // A big-endian integer of 1 to 4 bytes.
    if (payload.length > 4) return null;
    var value = 0;
    for (final b in payload) {
      value = (value << 8) | b;
    }
    return value > 0 ? '$value' : null;
  }
  if (type != 1 && type != 0) return null;
  final text = utf8.decode(payload, allowMalformed: true);
  if (text.contains('\u{FFFD}')) return null;
  final cleaned = text
      .replaceAll(RegExp(r'[\u0000-\u0008\u000B-\u001F\u007F]'), '')
      .trim();
  return cleaned.isEmpty ? null : cleaned;
}
