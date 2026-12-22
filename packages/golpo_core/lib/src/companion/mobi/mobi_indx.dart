/// The NCX index of a MOBI 6 book: its table of contents (add-companion-texts
/// task 2.8, design D5 "INDX for the table of contents").
///
/// The MOBI header names the main INDX record. It holds the TAGX table (which
/// tags each entry carries and how they are packed into control bytes), the
/// number of INDX data records that follow it and the number of CNCX records
/// (the labels) after those. Each data record lists its entries through its
/// IDXT table of 16-bit offsets; an entry is a short name, control bytes and
/// forward variable-width integers. NCX tags: 1 the text offset (`filepos`),
/// 3 the label's offset into the CNCX records, 4 the depth.
///
/// Every offset, count and length is checked against its record before use;
/// counts are bounded by [CompanionTextLimits.maxMobiIndexRecords] and
/// [CompanionTextLimits.maxMobiTocEntries]. Nothing throws: a broken index
/// is a [MobiFailure], which the converter treats as "no index".
library;

import 'dart:typed_data';

import '../epub/xml_reader.dart' show collapseWhitespace;
import '../ingest/limits.dart';
import 'mobi_container.dart';
import 'mobi_header.dart' show MobiTextEncoding;
import 'mobi_result.dart';

/// One table of contents entry: the byte [offset] into the text, the
/// plain-text [title] (whitespace collapsed, bounded) and the nesting
/// [depth] (0 for the top level).
final class MobiTocEntry {
  const MobiTocEntry({
    required this.offset,
    required this.title,
    required this.depth,
  });

  final int offset;
  final String title;
  final int depth;

  @override
  String toString() => 'MobiTocEntry($offset, "$title", $depth)';
}

const _indxHeaderMin = 56;
const _maxTags = 64;
const _maxValuesPerTag = 256;

Never _bad(String detail) => throw MobiError(MobiProblem.corrupt, detail);

int _u32(Uint8List b, int at) {
  if (at < 0 || at + 4 > b.length) _bad('INDX field past its record');
  return (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3];
}

int _u16(Uint8List b, int at) {
  if (at < 0 || at + 2 > b.length) _bad('IDXT entry past its record');
  return (b[at] << 8) | b[at + 1];
}

bool _magic(Uint8List b, int at, String m) {
  if (at < 0 || at + 4 > b.length) return false;
  for (var i = 0; i < 4; i++) {
    if (b[at + i] != m.codeUnitAt(i)) return false;
  }
  return true;
}

/// A forward variable-width integer at [at] (at most 4 bytes, the last one
/// marked by its high bit), not reading at or past [end].
(int value, int consumed) _vwi(Uint8List b, int at, int end) {
  var v = 0;
  for (var n = 0; n < 4; n++) {
    final i = at + n;
    if (i >= end || i >= b.length) _bad('variable-width integer cut off');
    final x = b[i];
    v = (v << 7) | (x & 0x7F);
    if (x & 0x80 != 0) return (v, n + 1);
  }
  _bad('variable-width integer too long');
}

int _bits(int v) {
  var n = 0;
  for (var x = v; x != 0; x >>= 1) {
    n += x & 1;
  }
  return n;
}

/// The counts the main INDX record declares: data records and CNCX
/// records.
({int data, int labels}) _counts(Uint8List main) {
  if (!_magic(main, 0, 'INDX')) _bad('not an INDX record');
  if (main.length < _indxHeaderMin) _bad('INDX header cut off');
  return (data: _u32(main, 24), labels: _u32(main, 52));
}

/// One entry of an INDX index: its [name] (the entry key, read as Latin-1)
/// and the values of each of its tags.
final class MobiIndexEntry {
  const MobiIndexEntry(this.name, this.tags);

  final String name;
  final Map<int, List<int>> tags;

  @override
  String toString() => 'MobiIndexEntry($name, $tags)';
}

/// A whole INDX index: its entries in index order and its CNCX labels.
final class MobiIndex {
  const MobiIndex(this.entries, this._labels, this.encoding);

  /// No index.
  static const empty = MobiIndex([], [], MobiTextEncoding.utf8);

  final List<MobiIndexEntry> entries;
  final List<Uint8List> _labels;
  final MobiTextEncoding encoding;

  /// The CNCX label at [offset] as plain, bounded text; '' when there is
  /// none or it is broken. Never throws.
  String label(int offset) {
    try {
      return _label(_labels, offset, encoding);
    } on MobiError {
      return '';
    }
  }
}

/// Reads the INDX index whose main record is [record] (an absolute index
/// from one of [part]'s getters): [MobiIndex.empty] when it is null. Never
/// throws.
Future<MobiResult<MobiIndex>> readMobiIndex(
  MobiContainer container,
  MobiPart part,
  int? record, {
  int maxEntries = CompanionTextLimits.maxMobiTocEntries,
}) async {
  final index = record;
  if (index == null) return const MobiOk(MobiIndex.empty);
  final main = await container.readRecord(index);
  if (main is! MobiOk<Uint8List>) {
    return (main as MobiFailure<Uint8List>).retyped();
  }
  final ({int data, int labels}) counts;
  try {
    counts = _counts(main.value);
  } on MobiError catch (e) {
    return MobiFailure(e.problem, e.detail);
  }
  const max = CompanionTextLimits.maxMobiIndexRecords;
  if (counts.data > max || counts.labels > max) {
    return MobiFailure(
      MobiProblem.overLimit,
      '${counts.data} INDX and ${counts.labels} CNCX records',
    );
  }
  if (index + counts.data + counts.labels >= part.recordEnd) {
    return const MobiFailure(
      MobiProblem.truncated,
      'INDX records past the part',
    );
  }
  final records = <Uint8List>[];
  for (var i = 1; i <= counts.data + counts.labels; i++) {
    final r = await container.readRecord(index + i);
    if (r is! MobiOk<Uint8List>) {
      return (r as MobiFailure<Uint8List>).retyped();
    }
    records.add(r.value);
  }
  return parseMobiIndex(
    main: main.value,
    dataRecords: records.sublist(0, counts.data),
    labelRecords: records.sublist(counts.data),
    encoding: part.encoding,
    maxEntries: maxEntries,
  );
}

/// Parses an INDX index from its records (pure; for the readers and the
/// fuzz tests): at most [maxEntries] entries. Never throws.
MobiResult<MobiIndex> parseMobiIndex({
  required Uint8List main,
  required List<Uint8List> dataRecords,
  required List<Uint8List> labelRecords,
  required MobiTextEncoding encoding,
  int maxEntries = CompanionTextLimits.maxMobiTocEntries,
}) {
  try {
    return MobiOk(
      MobiIndex(
        _entries(main, dataRecords, maxEntries),
        List.unmodifiable(labelRecords),
        encoding,
      ),
    );
  } on MobiError catch (e) {
    return MobiFailure(e.problem, e.detail);
  } on Object catch (e) {
    return MobiFailure(MobiProblem.corrupt, 'unexpected: $e');
  }
}

/// Reads the NCX index of [part]: an empty list when the header names
/// none. Never throws.
Future<MobiResult<List<MobiTocEntry>>> readMobiNcx(
  MobiContainer container,
  MobiPart part,
) async {
  final read = await readMobiIndex(container, part, part.ncxRecord);
  return switch (read) {
    MobiOk(:final value) => _protectNcx(() => _ncx(value)),
    MobiFailure() => read.retyped(),
  };
}

/// Parses an NCX index from its records (pure; for the reader and the
/// fuzz tests). Entries come in index order; an entry without an offset is
/// left out. Never throws.
MobiResult<List<MobiTocEntry>> parseMobiNcx({
  required Uint8List main,
  required List<Uint8List> dataRecords,
  required List<Uint8List> labelRecords,
  required MobiTextEncoding encoding,
}) {
  final parsed = parseMobiIndex(
    main: main,
    dataRecords: dataRecords,
    labelRecords: labelRecords,
    encoding: encoding,
  );
  return switch (parsed) {
    MobiOk(:final value) => _protectNcx(() => _ncx(value)),
    MobiFailure() => parsed.retyped(),
  };
}

MobiResult<List<MobiTocEntry>> _protectNcx(List<MobiTocEntry> Function() f) {
  try {
    return MobiOk(f());
  } on MobiError catch (e) {
    return MobiFailure(e.problem, e.detail);
  } on Object catch (e) {
    return MobiFailure(MobiProblem.corrupt, 'unexpected: $e');
  }
}

/// The MOBI 6 NCX entries of [index]: tag 1 the offset, 3 the label, 4 the
/// depth. A broken label refuses the index, as it always has.
List<MobiTocEntry> _ncx(MobiIndex index) => [
  for (final e in index.entries)
    if (e.tags[1]?.firstOrNull case final offset?)
      MobiTocEntry(
        offset: offset,
        title: switch (e.tags[3]?.firstOrNull) {
          null => '',
          final label => _label(index._labels, label, index.encoding),
        },
        depth: e.tags[4]?.firstOrNull ?? 0,
      ),
];

List<MobiIndexEntry> _entries(
  Uint8List main,
  List<Uint8List> data,
  int maxEntries,
) {
  _counts(main);
  final headerLength = _u32(main, 4);
  if (headerLength < _indxHeaderMin || headerLength + 12 > main.length) {
    _bad('INDX header length $headerLength');
  }
  if (!_magic(main, headerLength, 'TAGX')) _bad('no TAGX section');
  final tagxLength = _u32(main, headerLength + 4);
  if (tagxLength < 12 || headerLength + tagxLength > main.length) {
    _bad('TAGX length $tagxLength');
  }
  final controlBytes = _u32(main, headerLength + 8);
  if (controlBytes < 1 || controlBytes > 8) {
    _bad('$controlBytes control bytes');
  }
  final tags = <(int, int, int, int)>[];
  for (
    var at = headerLength + 12;
    at + 4 <= headerLength + tagxLength;
    at += 4
  ) {
    if (tags.length >= _maxTags) _bad('too many TAGX entries');
    tags.add((main[at], main[at + 1], main[at + 2], main[at + 3]));
  }
  var ends = 0;
  for (final t in tags) {
    if (t.$4 == 1) ends++;
  }
  if (ends > controlBytes) _bad('TAGX names more control bytes than it has');

  final out = <MobiIndexEntry>[];
  var total = 0;
  for (final rec in data) {
    if (!_magic(rec, 0, 'INDX')) _bad('not an INDX data record');
    final idxt = _u32(rec, 20);
    final count = _u32(rec, 24);
    total += count;
    if (total > maxEntries) {
      throw const MobiError(MobiProblem.overLimit, 'too many INDX entries');
    }
    if (!_magic(rec, idxt, 'IDXT') || idxt + 4 + 2 * count > rec.length) {
      _bad('IDXT table outside its record');
    }
    final starts = [
      for (var j = 0; j < count; j++) _u16(rec, idxt + 4 + 2 * j),
      idxt,
    ];
    for (var j = 0; j < count; j++) {
      final start = starts[j];
      final end = starts[j + 1];
      if (start >= end || end > idxt) _bad('INDX entry out of order');
      final nameLength = rec[start];
      final p = start + 1 + nameLength;
      if (p + controlBytes > end) _bad('INDX entry cut off');
      out.add(
        MobiIndexEntry(
          String.fromCharCodes(rec, start + 1, p),
          _tagMap(rec, p, end, controlBytes, tags),
        ),
      );
    }
  }
  return out;
}

/// The tag values of one entry (calibre's and libmobi's reading of TAGX).
Map<int, List<int>> _tagMap(
  Uint8List rec,
  int at,
  int end,
  int controlBytes,
  List<(int, int, int, int)> tags,
) {
  var control = 0;
  var ptr = at + controlBytes;
  final pending = <(int tag, int? count, int? bytes, int perEntry)>[];
  for (final (tag, perEntry, mask, endFlag) in tags) {
    if (endFlag == 1) {
      control++;
      continue;
    }
    if (control >= controlBytes) _bad('TAGX control byte out of range');
    if (mask == 0) continue;
    var value = rec[at + control] & mask;
    if (value == 0) continue;
    if (value == mask) {
      if (_bits(mask) > 1) {
        final (n, used) = _vwi(rec, ptr, end);
        ptr += used;
        pending.add((tag, null, n, perEntry));
      } else {
        pending.add((tag, 1, null, perEntry));
      }
    } else {
      var m = mask;
      while (m & 1 == 0) {
        m >>= 1;
        value >>= 1;
      }
      pending.add((tag, value, null, perEntry));
    }
  }
  final out = <int, List<int>>{};
  for (final (tag, count, bytes, perEntry) in pending) {
    final values = <int>[];
    if (count != null) {
      final n = count * perEntry;
      if (n > _maxValuesPerTag) _bad('too many values for tag $tag');
      for (var k = 0; k < n; k++) {
        final (v, used) = _vwi(rec, ptr, end);
        ptr += used;
        values.add(v);
      }
    } else {
      if (bytes! > 4 * _maxValuesPerTag) _bad('too many bytes for tag $tag');
      var consumed = 0;
      while (consumed < bytes) {
        final (v, used) = _vwi(rec, ptr, end);
        ptr += used;
        consumed += used;
        values.add(v);
      }
    }
    out.putIfAbsent(tag, () => values);
  }
  return out;
}

/// The label at [offset] of the CNCX records: record `offset >> 16`, a
/// variable-width length at `offset & 0xFFFF`, then the text.
String _label(List<Uint8List> labels, int offset, MobiTextEncoding encoding) {
  final r = offset >> 16;
  if (r >= labels.length) return '';
  final rec = labels[r];
  final pos = offset & 0xFFFF;
  if (pos >= rec.length) return '';
  final (length, used) = _vwi(rec, pos, rec.length);
  final from = pos + used;
  if (from + length > rec.length) return '';
  var title = collapseWhitespace(
    encoding.decode(Uint8List.sublistView(rec, from, from + length)),
  ).replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
  if (title.length > CompanionTextLimits.maxMobiTitleChars) {
    var cut = CompanionTextLimits.maxMobiTitleChars;
    final u = title.codeUnitAt(cut - 1);
    if (u >= 0xD800 && u <= 0xDBFF) cut--;
    title = title.substring(0, cut);
  }
  return title;
}
