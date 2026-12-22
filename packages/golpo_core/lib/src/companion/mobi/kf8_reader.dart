/// The structure of a KF8 book (add-companion-texts task 2.24, design D5
/// "KF8 content is read via the skeleton/fragment tables into XHTML"): the
/// flows of the FDST record, the skeleton and fragment tables, the original
/// XHTML parts reassembled from them, and the `kindle:` references of the
/// markup.
///
/// The decompressed text of a KF8 part is split into flows by its FDST
/// record: flow 0 is the XHTML of every part, the later flows are CSS and
/// SVG. Flow 0 holds, for each part in turn, its skeleton (the document
/// with its body content left out) followed by its fragments; each fragment
/// goes back into the growing skeleton at its insert position. Positions
/// (`kindle:pos`, NCX `pos`) count bytes of the reassembled parts laid end
/// to end, which is where flow 0 has each skeleton: part `k` covers
/// `[skeleton position, skeleton position + reassembled length)`.
///
/// Every position, length and count from the file is checked against the
/// flow before use; skeletons that overlap or go backwards, fragments that
/// leave their part, belong to another part or come out of sequence are
/// refused as [MobiProblem.corrupt] (or [MobiProblem.truncated] past the
/// text, [MobiProblem.overLimit] past a limit). The reassembled text is a
/// rearrangement of flow 0, so it is never larger than flow 0. Nothing
/// throws: every reader returns a [MobiResult].
library;

import 'dart:typed_data';

import '../ingest/limits.dart';
import 'mobi_indx.dart';
import 'mobi_result.dart';

Never _bad(MobiProblem p, String detail) => throw MobiError(p, detail);

MobiResult<T> _protect<T>(T Function() body) {
  try {
    return MobiOk(body());
  } on MobiError catch (e) {
    return MobiFailure(e.problem, e.detail);
  } on Object catch (e) {
    return MobiFailure(MobiProblem.corrupt, 'unexpected: $e');
  }
}

int _u32(Uint8List b, int at) {
  if (at < 0 || at + 4 > b.length) {
    _bad(MobiProblem.truncated, 'FDST field past its record');
  }
  return (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3];
}

// ------------------------------------------------------------------- FDST

/// One flow: bytes `[start, end)` of the raw text.
final class Kf8Flow {
  const Kf8Flow(this.start, this.end);

  final int start;
  final int end;

  int get length => end - start;

  @override
  String toString() => 'Kf8Flow($start, $end)';
}

/// Parses the FDST [record] of a text of [textLength] bytes: the flows in
/// order, ascending and not overlapping, inside the text. Never throws.
MobiResult<List<Kf8Flow>> parseKf8Fdst(Uint8List record, int textLength) =>
    _protect(() {
      if (record.length < 12 ||
          record[0] != 0x46 || // F
          record[1] != 0x44 || // D
          record[2] != 0x53 || // S
          record[3] != 0x54) {
        // T
        _bad(MobiProblem.corrupt, 'not an FDST record');
      }
      final tableAt = _u32(record, 4);
      final count = _u32(record, 8);
      if (count < 1) _bad(MobiProblem.corrupt, 'an FDST record with no flows');
      if (count > CompanionTextLimits.maxKf8Flows) {
        _bad(MobiProblem.overLimit, '$count flows');
      }
      if (tableAt < 12 || tableAt + 8 * count > record.length) {
        _bad(MobiProblem.truncated, 'FDST table past its record');
      }
      final out = <Kf8Flow>[];
      var previous = 0;
      for (var i = 0; i < count; i++) {
        final start = _u32(record, tableAt + 8 * i);
        final end = _u32(record, tableAt + 8 * i + 4);
        if (start < previous || end < start) {
          _bad(MobiProblem.corrupt, 'flow $i out of order or overlapping');
        }
        if (end > textLength) {
          _bad(MobiProblem.truncated, 'flow $i past the text');
        }
        out.add(Kf8Flow(start, end));
        previous = end;
      }
      return List.unmodifiable(out);
    });

// ----------------------------------------------------- skeletons, fragments

/// One skeleton entry: one original XHTML part.
final class Kf8Skeleton {
  const Kf8Skeleton({
    required this.name,
    required this.fragmentCount,
    required this.position,
    required this.length,
  });

  final String name;

  /// How many fragments (in table order, after those of the parts before)
  /// go into this skeleton.
  final int fragmentCount;

  /// Where the skeleton starts in flow 0, and its length.
  final int position;
  final int length;

  @override
  String toString() => 'Kf8Skeleton($name, $fragmentCount, $position, $length)';
}

/// One fragment entry.
final class Kf8Fragment {
  const Kf8Fragment({
    required this.insertPosition,
    required this.selector,
    required this.fileNumber,
    required this.sequence,
    required this.start,
    required this.length,
  });

  /// Where the fragment goes, in the position space of the reassembled
  /// parts (its part's skeleton position plus the offset in the part).
  final int insertPosition;

  /// The CNCX offset of the fragment's selector (`P-//*[@aid='0']`), or
  /// null; not needed to reassemble and never carried into the model.
  final int? selector;

  /// The skeleton (part) the fragment belongs to.
  final int fileNumber;
  final int sequence;

  /// The start field of the entry, and the fragment's length in flow 0.
  final int start;
  final int length;

  @override
  String toString() =>
      'Kf8Fragment($insertPosition, part $fileNumber, #$sequence, $length)';
}

List<int> _values(MobiIndexEntry e, int tag, int count, String what) {
  final v = e.tags[tag];
  if (v == null || v.length < count) {
    _bad(MobiProblem.corrupt, '$what "${e.name}" without tag $tag');
  }
  return v;
}

/// The skeleton table of [index] (tag 1 fragment count, tag 6 position and
/// length). Never throws.
MobiResult<List<Kf8Skeleton>> kf8SkeletonTable(MobiIndex index) => _protect(() {
  if (index.entries.length > CompanionTextLimits.maxKf8Parts) {
    _bad(MobiProblem.overLimit, '${index.entries.length} skeletons');
  }
  return List.unmodifiable([
    for (final e in index.entries)
      Kf8Skeleton(
        name: e.name,
        fragmentCount: _values(e, 1, 1, 'skeleton')[0],
        position: _values(e, 6, 2, 'skeleton')[0],
        length: _values(e, 6, 2, 'skeleton')[1],
      ),
  ]);
});

final RegExp _decimal = RegExp(r'^[0-9]{1,10}$');

/// The fragment table of [index] (the entry name is the insert position in
/// decimal; tag 2 the selector, 3 the part, 4 the sequence number, 6 the
/// start and length). Never throws.
MobiResult<List<Kf8Fragment>> kf8FragmentTable(MobiIndex index) => _protect(() {
  if (index.entries.length > CompanionTextLimits.maxKf8Fragments) {
    _bad(MobiProblem.overLimit, '${index.entries.length} fragments');
  }
  final out = <Kf8Fragment>[];
  for (final e in index.entries) {
    final name = e.name.trim();
    if (!_decimal.hasMatch(name)) {
      _bad(MobiProblem.corrupt, 'fragment insert position "${e.name}"');
    }
    final range = _values(e, 6, 2, 'fragment');
    out.add(
      Kf8Fragment(
        insertPosition: int.parse(name),
        selector: e.tags[2]?.firstOrNull,
        fileNumber: _values(e, 3, 1, 'fragment')[0],
        sequence: _values(e, 4, 1, 'fragment')[0],
        start: range[0],
        length: range[1],
      ),
    );
  }
  return List.unmodifiable(out);
});

/// One KF8 NCX entry: by fragment ([fragment] and [offset] into it, tag 6)
/// or, when [fragment] is null, by position ([offset], tag 1); its label
/// (tag 3) and depth (tag 4).
final class Kf8TocEntry {
  const Kf8TocEntry({
    required this.fragment,
    required this.offset,
    required this.title,
    required this.depth,
  });

  final int? fragment;
  final int offset;
  final String title;
  final int depth;

  @override
  String toString() => 'Kf8TocEntry($fragment, $offset, "$title", $depth)';
}

/// The entries of a KF8 NCX [index], in index order; an entry with neither
/// a fragment position nor a position is left out. Never throws.
List<Kf8TocEntry> kf8TocEntries(MobiIndex index) {
  final out = <Kf8TocEntry>[];
  for (final e in index.entries) {
    final fid = e.tags[6];
    final pos = e.tags[1]?.firstOrNull;
    final label = e.tags[3]?.firstOrNull;
    final title = label == null ? '' : index.label(label);
    final depth = e.tags[4]?.firstOrNull ?? 0;
    if (fid != null && fid.length >= 2) {
      out.add(
        Kf8TocEntry(
          fragment: fid[0],
          offset: fid[1],
          title: title,
          depth: depth,
        ),
      );
    } else if (pos != null) {
      out.add(
        Kf8TocEntry(fragment: null, offset: pos, title: title, depth: depth),
      );
    }
  }
  return out;
}

// --------------------------------------------------------------- assembly

/// One reassembled XHTML part.
final class Kf8Part {
  const Kf8Part({
    required this.number,
    required this.start,
    required this.bytes,
  });

  /// The part (skeleton) number, from 0.
  final int number;

  /// Its first position: the skeleton's position in flow 0.
  final int start;

  /// The reassembled XHTML, still encoded.
  final Uint8List bytes;

  /// One past its last position.
  int get end => start + bytes.length;
}

/// Where a position falls: [part], and [offset] bytes into it.
final class Kf8Location {
  const Kf8Location(this.part, this.offset, this.position);

  final int part;
  final int offset;

  /// The position itself.
  final int position;

  @override
  String toString() => 'Kf8Location(part $part + $offset)';
}

/// The reassembled parts of flow 0 and the fragment table their positions
/// are named by.
final class Kf8Text {
  const Kf8Text(this.parts, this.fragments);

  final List<Kf8Part> parts;
  final List<Kf8Fragment> fragments;

  /// The part holding [position], or null when none does.
  Kf8Location? locate(int position) {
    var lo = 0;
    var hi = parts.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final p = parts[mid];
      if (position < p.start) {
        hi = mid - 1;
      } else if (position >= p.end) {
        lo = mid + 1;
      } else {
        return Kf8Location(mid, position - p.start, position);
      }
    }
    // A position at the very end of a part (an empty last fragment) still
    // names that part.
    for (final p in parts) {
      if (position == p.end && p.bytes.isNotEmpty) {
        return Kf8Location(p.number, p.bytes.length, position);
      }
    }
    return null;
  }

  /// The position of `kindle:pos:fid:[fragment]:off:[offset]`, or null when
  /// there is no such fragment or the position is in no part.
  Kf8Location? locateFragment(int fragment, int offset) {
    if (fragment < 0 || fragment >= fragments.length || offset < 0) {
      return null;
    }
    return locate(fragments[fragment].insertPosition + offset);
  }
}

/// Reassembles the parts of [flow] (flow 0) from [skeletons] and
/// [fragments]. With no skeletons, flow 0 is one part. Never throws.
MobiResult<Kf8Text> assembleKf8Text(
  Uint8List flow,
  List<Kf8Skeleton> skeletons,
  List<Kf8Fragment> fragments,
) => _protect(() {
  if (skeletons.isEmpty) {
    return Kf8Text([Kf8Part(number: 0, start: 0, bytes: flow)], fragments);
  }
  if (skeletons.length > CompanionTextLimits.maxKf8Parts) {
    _bad(MobiProblem.overLimit, '${skeletons.length} skeletons');
  }
  if (fragments.length > CompanionTextLimits.maxKf8Fragments) {
    _bad(MobiProblem.overLimit, '${fragments.length} fragments');
  }
  final parts = <Kf8Part>[];
  var previousEnd = 0;
  var next = 0; // the next fragment of the table
  var sequence = -1;
  for (var k = 0; k < skeletons.length; k++) {
    final s = skeletons[k];
    if (s.position < previousEnd) {
      _bad(MobiProblem.corrupt, 'skeleton $k overlaps or goes backwards');
    }
    if (s.position + s.length > flow.length) {
      _bad(MobiProblem.truncated, 'skeleton $k past the text');
    }
    if (s.fragmentCount > CompanionTextLimits.maxKf8FragmentsPerPart) {
      _bad(MobiProblem.overLimit, '${s.fragmentCount} fragments in part $k');
    }
    if (next + s.fragmentCount > fragments.length) {
      _bad(MobiProblem.truncated, 'part $k names missing fragments');
    }
    final pieces = _Pieces(s.position, s.position + s.length);
    var base = s.position + s.length;
    var lastInsert = 0;
    for (var i = 0; i < s.fragmentCount; i++) {
      final f = fragments[next + i];
      if (f.fileNumber != k) {
        _bad(
          MobiProblem.corrupt,
          'fragment ${next + i} of part $k says '
          'part ${f.fileNumber}',
        );
      }
      if (f.sequence <= sequence) {
        _bad(MobiProblem.corrupt, 'fragment ${next + i} out of sequence');
      }
      sequence = f.sequence;
      if (f.length < 0 || base + f.length > flow.length) {
        _bad(MobiProblem.truncated, 'fragment ${next + i} past the text');
      }
      final at = f.insertPosition - s.position;
      if (at < 0 || at > pieces.length) {
        _bad(MobiProblem.corrupt, 'fragment ${next + i} outside its part');
      }
      if (at < lastInsert) {
        _bad(MobiProblem.corrupt, 'fragment ${next + i} out of order');
      }
      lastInsert = at;
      pieces.insert(at, base, base + f.length);
      base += f.length;
    }
    next += s.fragmentCount;
    previousEnd = base;
    parts.add(Kf8Part(number: k, start: s.position, bytes: pieces.join(flow)));
  }
  return Kf8Text(List.unmodifiable(parts), fragments);
});

/// A part being reassembled: ranges of flow 0 in order. Insertions come at
/// non-decreasing offsets, so the place of the last one is kept and the
/// search only moves forward.
final class _Pieces {
  _Pieces(int from, int to) {
    if (to > from) {
      _from.add(from);
      _to.add(to);
      length = to - from;
    }
  }

  final List<int> _from = [];
  final List<int> _to = [];
  int length = 0;

  int _at = 0; // piece index of the last insertion
  int _atOffset = 0; // offset where that piece starts

  void insert(int offset, int from, int to) {
    if (to <= from) return;
    while (_at < _from.length && _atOffset + (_to[_at] - _from[_at]) < offset) {
      _atOffset += _to[_at] - _from[_at];
      _at++;
    }
    if (_at >= _from.length) {
      // Only at the very end.
      _from.add(from);
      _to.add(to);
    } else if (offset == _atOffset) {
      _from.insert(_at, from);
      _to.insert(_at, to);
    } else {
      final pieceLength = _to[_at] - _from[_at];
      if (offset == _atOffset + pieceLength) {
        _atOffset = offset;
        _at++;
        _from.insert(_at, from);
        _to.insert(_at, to);
      } else {
        final split = _from[_at] + (offset - _atOffset);
        final tail = _to[_at];
        _to[_at] = split;
        _from.insertAll(_at + 1, [from, split]);
        _to.insertAll(_at + 1, [to, tail]);
        _atOffset = offset;
        _at++;
      }
    }
    length += to - from;
  }

  Uint8List join(Uint8List flow) {
    final out = Uint8List(length);
    var at = 0;
    for (var i = 0; i < _from.length; i++) {
      out.setRange(at, at + _to[i] - _from[i], flow, _from[i]);
      at += _to[i] - _from[i];
    }
    return out;
  }
}

// ---------------------------------------------------------- kindle: links

/// A `kindle:` reference of KF8 markup.
sealed class KindleLink {
  const KindleLink();
}

/// `kindle:pos:fid:XXXX:off:YYYYYYYYYY`: [offset] bytes after the start of
/// fragment [fragment] (both base 32).
final class KindlePosition extends KindleLink {
  const KindlePosition(this.fragment, this.offset);

  final int fragment;
  final int offset;

  @override
  String toString() => 'KindlePosition($fragment, $offset)';
}

/// `kindle:flow:NNNN?mime=...`: flow [flow] (base 32) of the FDST record.
final class KindleFlow extends KindleLink {
  const KindleFlow(this.flow, this.mediaType);

  final int flow;

  /// The `mime` parameter in lower case, or '' when there is none.
  final String mediaType;

  @override
  String toString() => 'KindleFlow($flow, $mediaType)';
}

/// `kindle:embed:NNNN?mime=...`: resource [resource] (base 32, from 1) of
/// the book, an image record.
final class KindleEmbed extends KindleLink {
  const KindleEmbed(this.resource, this.mediaType);

  final int resource;
  final String mediaType;

  @override
  String toString() => 'KindleEmbed($resource, $mediaType)';
}

const _base32 = '[0-9A-Va-v]{1,10}';
const _mime = r'(?:\?mime=([A-Za-z0-9.+/-]{1,64}))?';
final RegExp _pos = RegExp(
  '^kindle:pos:fid:($_base32):off:($_base32)\$',
  caseSensitive: false,
);
final RegExp _flow = RegExp(
  '^kindle:flow:($_base32)$_mime\$',
  caseSensitive: false,
);
final RegExp _embed = RegExp(
  '^kindle:embed:($_base32)$_mime\$',
  caseSensitive: false,
);

/// [digits] read in base 32 (`0`-`9`, `A`-`V`).
int _b32(String digits) {
  var v = 0;
  for (final c in digits.toUpperCase().codeUnits) {
    v = v * 32 + (c <= 0x39 ? c - 0x30 : c - 0x41 + 10);
  }
  return v;
}

/// The `kindle:` reference [raw], or null when it is none this reader
/// knows (such a link becomes plain text). Never throws.
KindleLink? parseKindleLink(String raw) {
  final s = raw.trim();
  if (s.length > 160) return null;
  final p = _pos.firstMatch(s);
  if (p != null) return KindlePosition(_b32(p[1]!), _b32(p[2]!));
  final f = _flow.firstMatch(s);
  if (f != null) return KindleFlow(_b32(f[1]!), (f[2] ?? '').toLowerCase());
  final e = _embed.firstMatch(s);
  if (e != null) return KindleEmbed(_b32(e[1]!), (e[2] ?? '').toLowerCase());
  return null;
}

/// Every `kindle:` reference written in [bytes] (a part, still encoded; the
/// references are ASCII), in order, at most [max]. A reference that is part
/// of the text rather than an attribute is harmless: it only places an
/// anchor or reads a resource the markup did not use.
List<KindleLink> scanKindleLinks(Uint8List bytes, int max) {
  final out = <KindleLink>[];
  final text = String.fromCharCodes(bytes);
  for (final m in _anywhere.allMatches(text)) {
    if (out.length >= max) break;
    final link = parseKindleLink(m[0]!);
    if (link != null) out.add(link);
  }
  return out;
}

final RegExp _anywhere = RegExp(
  'kindle:(?:pos:fid:$_base32:off:$_base32|(?:flow|embed):$_base32$_mime)',
  caseSensitive: false,
);

// ---------------------------------------------------------------- anchors

/// [bytes] (one part) with an empty anchor element `<a id="ID"></a>` for
/// each `(offset, ID)` of [anchors], where markup allows one: an offset
/// inside a tag, comment or CDATA section moves past it; an offset inside
/// text moves back to the start of that text (so it lands on the block that
/// holds the offset); and it stays inside the body. [anchors] ids must be
/// plain ASCII names. Never throws.
Uint8List injectKf8Anchors(Uint8List bytes, List<(int, String)> anchors) {
  if (anchors.isEmpty) return bytes;
  final m = _Markup(bytes);
  final placed = <(int, int, String)>[
    for (var i = 0; i < anchors.length; i++)
      (m.anchorPoint(anchors[i].$1), i, anchors[i].$2),
  ]..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2 - b.$2);
  final out = BytesBuilder(copy: false);
  var last = 0;
  for (final (at, _, id) in placed) {
    if (at > last) out.add(Uint8List.sublistView(bytes, last, at));
    out.add('<a id="$id"></a>'.codeUnits);
    last = at;
  }
  if (last < bytes.length) out.add(Uint8List.sublistView(bytes, last));
  return out.takeBytes();
}

/// The tags, comments and CDATA sections of a part, and its body.
final class _Markup {
  _Markup(this.bytes) {
    final n = bytes.length;
    var i = 0;
    while (i < n) {
      if (bytes[i] != 0x3C) {
        i++;
        continue;
      }
      final end = _end(i);
      _starts.add(i);
      _ends.add(end);
      i = end;
    }
    var bodyStart = -1;
    var bodyEnd = -1;
    for (var s = 0; s < _starts.length; s++) {
      if (bodyStart < 0 && _named(_starts[s] + 1, 'body')) bodyStart = _ends[s];
      if (_named(_starts[s] + 1, '/body')) bodyEnd = _starts[s];
    }
    if (bodyStart < 0) {
      // No body: anywhere inside the root element.
      for (var s = 0; s < _starts.length; s++) {
        final at = _starts[s] + 1;
        if (at < n && _letter(bytes[at])) {
          bodyStart = _ends[s];
          break;
        }
      }
      for (var s = _starts.length - 1; s >= 0; s--) {
        final at = _starts[s] + 1;
        if (at < n && bytes[at] == 0x2F) {
          bodyEnd = _starts[s];
          break;
        }
      }
    }
    _bodyStart = bodyStart < 0 ? 0 : bodyStart;
    _bodyEnd = bodyEnd < _bodyStart ? n : bodyEnd;
  }

  final Uint8List bytes;
  final List<int> _starts = [];
  final List<int> _ends = [];
  late final int _bodyStart;
  late final int _bodyEnd;

  static bool _letter(int c) =>
      (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

  bool _startsWith(int at, String s) {
    if (at + s.length > bytes.length) return false;
    for (var k = 0; k < s.length; k++) {
      if (bytes[at + k] != s.codeUnitAt(k)) return false;
    }
    return true;
  }

  /// Whether a tag named [name] (case ignored) starts at [at].
  bool _named(int at, String name) {
    if (at + name.length > bytes.length) return false;
    for (var k = 0; k < name.length; k++) {
      if (bytes[at + k] | 0x20 != name.codeUnitAt(k) | 0x20) return false;
    }
    final after = at + name.length;
    if (after >= bytes.length) return true;
    final c = bytes[after];
    return c == 0x3E || c == 0x2F || c == 0x20 || (c >= 0x09 && c <= 0x0D);
  }

  int _find(int from, String s) {
    final n = bytes.length;
    for (var i = from; i + s.length <= n; i++) {
      if (_startsWith(i, s)) return i + s.length;
    }
    return n;
  }

  /// One past the end of the markup that starts with `<` at [at].
  int _end(int at) {
    if (_startsWith(at, '<!--')) return _find(at + 4, '-->');
    if (_startsWith(at, '<![CDATA[')) return _find(at + 9, ']]>');
    final n = bytes.length;
    final limit = at + CompanionTextLimits.maxMobiTagBytes < n
        ? at + CompanionTextLimits.maxMobiTagBytes
        : n;
    var quote = 0;
    for (var j = at + 1; j < limit; j++) {
      final c = bytes[j];
      if (quote != 0) {
        if (c == quote) quote = 0;
      } else if (c == 0x22 || c == 0x27) {
        quote = c;
      } else if (c == 0x3E) {
        return j + 1;
      }
    }
    // Unclosed quotes (or a tag too long): the next '>' ends it.
    for (var j = at + 1; j < n; j++) {
      if (bytes[j] == 0x3E) return j + 1;
    }
    return n;
  }

  /// Where an anchor for [offset] goes.
  int anchorPoint(int offset) {
    final p = offset < 0 ? 0 : (offset > bytes.length ? bytes.length : offset);
    var lo = 0;
    var hi = _starts.length - 1;
    var s = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (_starts[mid] <= p) {
        s = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    int q;
    if (s < 0) {
      q = 0;
    } else if (p == _starts[s]) {
      q = p;
    } else {
      // Inside markup: past it; in the text after it: the text's start.
      q = _ends[s];
    }
    if (q < _bodyStart) q = _bodyStart;
    if (q > _bodyEnd) q = _bodyEnd;
    return q;
  }
}
