/// MOBI and KF8 cases of the text format fuzz test: valid books built in code
/// (MOBI 6, KF8 only, combined, bare PalmDOC; none, PalmDOC and HUFF/CDIC
/// compression) mutated by the structure of the container (add-companion-
/// texts task 2.21; design D5, the MOBI reader's `MobiProblem` list).
library;

import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:image/image.dart' as img;

import '../support/mobi_fixtures.dart';
import 'text_fuzz_common.dart';

/// Which kind of book a case started from.
enum _Variant { mobi6, kf8, combined, palmDoc }

class _Ctx {
  _Ctx(this.variant, this.compression, this.encoding);
  final _Variant variant;
  final int compression;
  final int encoding;
}

/// Records of a PalmDB file, read defensively (a mutation may already have
/// damaged the table).
class _Db {
  _Db(this.f) {
    if (f.length >= 78) {
      final n = f.get16(76);
      for (var i = 0; i < n && 78 + 8 * i + 4 <= f.length; i++) {
        offs.add(f.get32(78 + 8 * i));
      }
    }
  }

  final Uint8List f;
  final List<int> offs = [];

  int get count => offs.length;

  (int, int)? rec(int i) {
    if (i < 0 || i >= offs.length) return null;
    final s = offs[i];
    final e = i + 1 < offs.length ? offs[i + 1] : f.length;
    if (s < 0 || s > f.length || e > f.length || e < s) return null;
    return (s, e);
  }

  /// First record that starts with [magic].
  int? find(String magic, [int from = 0]) {
    for (var i = from; i < offs.length; i++) {
      final r = rec(i);
      if (r == null || r.$2 - r.$1 < magic.length) continue;
      if (String.fromCharCodes(f, r.$1, r.$1 + magic.length) == magic) return i;
    }
    return null;
  }

  List<int> all(String magic) => [
    for (var i = 0; i < offs.length; i++)
      if (find(magic, i) == i) i,
  ];

  int get textRecords => rec(0) == null ? 0 : f.get16(rec(0)!.$1 + 8);
}

final List<(double, Mut Function(Rng, FuzzCase, _Ctx))> _mutators = [
  // PalmDB table
  (2, _swapOffsets),
  (2, _offsetPastEnd),
  (1, _recordZeroEarly),
  (1, _countZero),
  (2, _countLies),
  (2, _equalOffsets),
  (1, _wrongType),
  (3, _benignFields),
  // headers
  (2, _drm),
  (2, _compressionUnknown),
  (2, _encodingUnknown),
  (2, _textLengthLies),
  (2, _recordSizeLies),
  (2, _recordCountLies),
  (3, _headerFieldRandom),
  (2, _headerLengthLies),
  (2, _extraFlags),
  // EXTH
  (3, _exthDamage),
  (2, _exthBoundary),
  // text
  (3, _palmDocGarbage),
  (2, _backReferenceFirst),
  (2, _trailingEntries),
  (3, _huffDamage),
  (2, _huffSelfReference),
  (2, _cdicBits),
  (1, _noneCompressionShort),
  // indexes and KF8
  (4, _indxDamage),
  (3, _fdstDamage),
  (2, _kf8LinkDamage),
  (2, _imageRecordDamage),
  (2, _overwriteRecord),
];

String _body(Rng r, int k) {
  final b = StringBuffer();
  for (var p = 0; p < r.range(2, 8); p++) {
    b.write('<p>${r.sentence(r.range(8, 40))} café — “q”.</p>');
  }
  if (r.chance(0.3)) b.write('<blockquote>${r.sentence(10)}</blockquote>');
  if (r.chance(0.3)) {
    b.write('<ul><li>${r.sentence(3)}</li><li>${r.sentence(4)}</li></ul>');
  }
  if (r.chance(0.2)) {
    b.write(
      '<table><tr><td>${r.sentence(2)}</td><td>${r.sentence(2)}</td></tr></table>',
    );
  }
  if (r.chance(0.2)) b.write('<img recindex="0001"/>');
  if (r.chance(0.2)) b.write('<script>ZQ9MOBISCRIPT$k</script>');
  return b.toString();
}

/// A MOBI 6 template with `{{at:}}` and `{{pos:}}` marks.
String _mobi6Template(Rng r, int chapters) {
  final b = StringBuffer('<html><head><guide></guide></head><body>');
  b.write('<h1>${r.sentence(3)}</h1><p>${r.sentence(10)}</p>');
  for (var c = 1; c <= chapters; c++) {
    b.write('<mbp:pagebreak/>{{at:c$c}}<h2>Chapter $c</h2>');
    b.write(_body(r, c));
    if (c < chapters && r.chance(0.5)) {
      b.write('<p><a filepos={{pos:c${c + 1}}}>next</a></p>');
    }
  }
  b.write('</body></html>');
  return b.toString();
}

Uint8List _png(Rng r) {
  final image = img.Image(
    width: r.range(1, 12),
    height: r.range(1, 12),
    numChannels: 3,
  )..clear(img.ColorRgb8(r.n(256), r.n(256), r.n(256)));
  return img.encodePng(image);
}

/// A MOBI case from [r].
FuzzCase mobiCase(Rng r) {
  final variant = _Variant.values[r.weighted([4, 4, 2, 1])];
  final compression = variant == _Variant.palmDoc
      ? r.pick([1, 2])
      : r.pick([MobiCodes.palmDoc, MobiCodes.palmDoc, 1, MobiCodes.huffCdic]);
  final encoding = r.chance(0.8) ? 65001 : 1252;
  final chapters = r.range(1, 5);
  final images = [for (var i = 0; i < r.range(0, 2); i++) _png(r)];
  final recordSize = r.pick([4096, 4096, 2048, 8192]);
  final title = r.sentence(3);
  late Uint8List file;
  switch (variant) {
    case _Variant.mobi6:
      final html = withFilepos(_mobi6Template(r, chapters), encoding: encoding);
      file = buildMobi(
        html: html,
        compression: compression,
        encoding: encoding,
        images: images,
        recordSize: recordSize,
        title: title,
        extraFlags: r.chance(0.2) ? 1 : 0,
        indxRecords: r.chance(0.6)
            ? buildNcxIndex([
                for (var c = 1; c <= chapters; c++)
                  (
                    byteOffsetOf(html, '<h2>Chapter $c', encoding: encoding),
                    'Chapter $c',
                    0,
                  ),
              ], encoding: encoding)
            : null,
        indx: r.chance(0.1),
      );
    case _Variant.kf8:
    case _Variant.combined:
      final kf8 = _kf8Content(r, chapters, encoding);
      file = buildMobi(
        html: variant == _Variant.combined
            ? withFilepos(_mobi6Template(r, chapters), encoding: encoding)
            : null,
        kf8: kf8,
        kf8Only: variant == _Variant.kf8,
        compression: compression,
        encoding: encoding,
        images: images,
        recordSize: recordSize,
        title: title,
      );
    case _Variant.palmDoc:
      file = palmDocBook(
        [for (var i = 0; i < chapters * 3; i++) r.sentence(60)].join('\n'),
        compression: compression,
      );
  }
  final ctx = _Ctx(variant, compression, encoding);
  final c = FuzzCase('mobi', file, [], [
    for (var k = 1; k <= 5; k++) 'zq9mobiscript$k',
  ]);
  final count = r.pick([0, 1, 1, 1, 2, 3]);
  for (var i = 0; i < count; i++) {
    final weights = [for (final m in _mutators) m.$1];
    c.muts.add(_mutators[r.weighted(weights)].$2(r, c, ctx));
  }
  if (r.chance(0.15)) c.muts.add(damageBytes(r, c, keepHead: 0));
  // Damage to the markup (a flipped bit in `<script>` leaves its text as
  // text) can legitimately show planted words: the planted-script check
  // holds only for books whose text was not touched.
  if (c.muts.any((m) => m.kind != 'table.benign-fields')) c.forbidden.clear();
  return c;
}

Kf8Content _kf8Content(Rng r, int chapters, int encoding) {
  final files = [
    for (var c = 1; c <= chapters; c++)
      '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>t</title></head><body>'
          '{{at:c$c}}<h2>Chapter $c</h2>${_body(r, c)}'
          '${c < chapters && r.chance(0.5) ? '<p><a href="{{pos:c${c + 1}}}">next</a></p>' : ''}'
          '${r.chance(0.3) ? '{{frag}}<p>${r.sentence(8)}</p>' : ''}'
          '</body></html>',
  ];
  return buildKf8Content(
    files: files,
    flows: r.chance(0.4) ? ['p { margin: 0; } .x { display:none }'] : const [],
    ncx: r.chance(0.7)
        ? [for (var c = 1; c <= chapters; c++) ('c$c', 'Chapter $c', 0)]
        : const [],
    fragmentBytes: r.chance(0.3) ? r.range(40, 400) : 0,
    encoding: encoding,
  );
}

// ------------------------------------------------------------ PalmDB table

Mut _swapOffsets(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  if (db.count < 2) return const Mut('table.swap-offsets', Cert.unknown);
  final i = r.n(db.count - 1);
  final j = i + 1 + r.n(db.count - i - 1);
  if (db.offs[i] == db.offs[j]) {
    return const Mut('table.swap-offsets', Cert.unknown);
  }
  c.bytes.put32(78 + 8 * i, db.offs[j]);
  c.bytes.put32(78 + 8 * j, db.offs[i]);
  return const Mut('table.swap-offsets', Cert.reject);
}

Mut _offsetPastEnd(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  if (db.count < 1) return const Mut('table.offset-past-end', Cert.unknown);
  final i = r.n(db.count);
  c.bytes.put32(
    78 + 8 * i,
    r.pick([
      c.bytes.length + 1,
      c.bytes.length + 100,
      c.bytes.length + (1 << 20),
      0x7FFFFFFF,
      0xFFFFFFFF,
    ]),
  );
  return const Mut('table.offset-past-end', Cert.reject);
}

Mut _recordZeroEarly(Rng r, FuzzCase c, _Ctx x) {
  c.bytes.put32(78, r.n(78));
  return const Mut('table.record0-in-header', Cert.reject);
}

Mut _countZero(Rng r, FuzzCase c, _Ctx x) {
  c.bytes.put16(76, 0);
  return const Mut('table.count-zero', Cert.reject);
}

Mut _countLies(Rng r, FuzzCase c, _Ctx x) {
  final n = c.bytes.get16(76);
  c.bytes.put16(76, r.pick([n + 1, n - 1, n * 2, 0xFFFF, 1, 2]));
  return const Mut('table.count-lies', Cert.unknown);
}

Mut _equalOffsets(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  if (db.count < 2) return const Mut('table.equal-offsets', Cert.unknown);
  final i = r.n(db.count - 1);
  c.bytes.put32(78 + 8 * (i + 1), db.offs[i]);
  return const Mut('table.equal-offsets', Cert.unknown);
}

Mut _wrongType(Rng r, FuzzCase c, _Ctx x) {
  for (var i = 60; i < 68; i++) {
    c.bytes[i] = r.n(256);
  }
  return const Mut('table.wrong-type', Cert.reject);
}

/// Fields the reader never looks at: name, attributes, dates, the
/// application and sort info offsets, every record's attributes and unique
/// id. Changing them must change nothing.
Mut _benignFields(Rng r, FuzzCase c, _Ctx x) {
  final b = c.bytes;
  final nameLength = b.length < 32 ? 0 : 32;
  for (var i = 0; i < nameLength; i++) {
    b[i] = r.chance(0.8) ? 0x20 + r.n(95) : 0;
  }
  for (var i = 32; i < 52 && i < b.length; i++) {
    b[i] = r.n(256);
  }
  final db = _Db(b);
  for (var i = 0; i < db.count; i++) {
    for (var k = 4; k < 8; k++) {
      if (78 + 8 * i + k < b.length) {
        b[78 + 8 * i + k] = r.n(256);
      }
    }
  }
  return const Mut('table.benign-fields', Cert.accept);
}

// ----------------------------------------------------------------- headers

Mut _drm(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final r0 = db.rec(0);
  if (r0 == null) return const Mut('header.drm', Cert.unknown);
  c.bytes.put16(r0.$1 + 12, r.pick([1, 2, 3, 0x4000]));
  return const Mut('header.drm', Cert.reject, {TextRefusal.drmProtected});
}

Mut _compressionUnknown(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final r0 = db.rec(0);
  if (r0 == null) return const Mut('header.compression', Cert.unknown);
  c.bytes.put16(r0.$1, r.pick([0, 3, 4, 17481, 0xFFFF, 1000]));
  return const Mut('header.compression', Cert.reject, {
    TextRefusal.mobiUnsupported,
  });
}

Mut _encodingUnknown(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final r0 = db.rec(0);
  if (r0 == null || x.variant == _Variant.palmDoc) {
    return const Mut('header.encoding', Cert.unknown);
  }
  c.bytes.put32(r0.$1 + 28, r.pick([0, 1, 936, 1251, 65000, 0xFFFFFFFF]));
  return const Mut('header.encoding', Cert.reject, {
    TextRefusal.mobiUnsupported,
  });
}

Mut _textLengthLies(Rng r, FuzzCase c, _Ctx x) {
  final r0 = _Db(c.bytes).rec(0);
  if (r0 != null) c.bytes.put32(r0.$1 + 4, r.edge32());
  return const Mut('header.text-length', Cert.unknown);
}

Mut _recordSizeLies(Rng r, FuzzCase c, _Ctx x) {
  final r0 = _Db(c.bytes).rec(0);
  if (r0 != null) {
    c.bytes.put16(
      r0.$1 + 10,
      r.pick([0, 1, 2, 100, 4095, 4097, 32768, 32769, 0xFFFF]),
    );
  }
  return const Mut('header.record-size', Cert.unknown);
}

Mut _recordCountLies(Rng r, FuzzCase c, _Ctx x) {
  final r0 = _Db(c.bytes).rec(0);
  if (r0 != null) {
    final n = c.bytes.get16(r0.$1 + 8);
    c.bytes.put16(r0.$1 + 8, r.pick([0, 1, n + 1, n - 1, n * 3, 0xFFFF]));
  }
  return const Mut('header.record-count', Cert.unknown);
}

Mut _headerFieldRandom(Rng r, FuzzCase c, _Ctx x) {
  final r0 = _Db(c.bytes).rec(0);
  if (r0 == null) return const Mut('header.field', Cert.unknown);
  final at =
      r0.$1 +
      r.n(300 < r0.$2 - r0.$1 ? 300 : (r0.$2 - r0.$1 < 1 ? 1 : r0.$2 - r0.$1));
  if (r.chance(0.5)) {
    c.bytes.put32(at, r.edge32());
  } else {
    c.bytes.put16(at, r.edge32());
  }
  return const Mut('header.field', Cert.unknown);
}

Mut _headerLengthLies(Rng r, FuzzCase c, _Ctx x) {
  final r0 = _Db(c.bytes).rec(0);
  if (r0 != null) {
    c.bytes.put32(
      r0.$1 + 20,
      r.pick([0, 4, 8, 100, 231, 233, 264, 1000, 0x100000, 0xFFFFFFFF]),
    );
  }
  return const Mut('header.length', Cert.unknown);
}

Mut _extraFlags(Rng r, FuzzCase c, _Ctx x) {
  final r0 = _Db(c.bytes).rec(0);
  if (r0 != null) c.bytes.put16(r0.$1 + 16 + 226, r.n(0x10000));
  return const Mut('header.trailing-flags', Cert.unknown);
}

// -------------------------------------------------------------------- EXTH

int? _exthAt(_Db db) {
  final r0 = db.rec(0);
  if (r0 == null) return null;
  for (var i = r0.$1 + 16; i + 12 <= r0.$2 && i < r0.$1 + 1024; i++) {
    if (db.f[i] == 0x45 && String.fromCharCodes(db.f, i, i + 4) == 'EXTH') {
      return i;
    }
  }
  return null;
}

Mut _exthDamage(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final at = _exthAt(db);
  if (at == null) return const Mut('exth.none', Cert.unknown);
  switch (r.n(6)) {
    case 0:
      c.bytes.put32(at + 4, r.edge32());
      return const Mut('exth.length', Cert.unknown);
    case 1:
      c.bytes.put32(at + 8, r.pick([0, 1, 1024, 1025, 100000, 0xFFFFFFFF]));
      return const Mut('exth.count', Cert.unknown);
    case 2:
      c.bytes.put32(at + 16, r.edge32());
      return const Mut('exth.record-length', Cert.unknown);
    case 3:
      c.bytes.put32(
        at + 12,
        r.pick([100, 106, 201, 503, 524, 116, 121, 0xFFFFFFFF, r.n(1000)]),
      );
      return const Mut('exth.record-type', Cert.unknown);
    case 4:
      final end = (at + 4 + c.bytes.get32(at + 4)).clamp(
        at + 12,
        c.bytes.length,
      );
      for (var i = 0; i < r.range(1, 6); i++) {
        c.bytes[at + 12 + r.n(end - at - 12)] = r.pick([0xFF, 0xC0, 0, 0x80]);
      }
      return const Mut('exth.bad-bytes', Cert.unknown);
    default:
      // Many tiny records: a count and length that cover more than the data.
      c.bytes.put32(at + 8, 5000);
      return const Mut('exth.too-many', Cert.unknown);
  }
}

Mut _exthBoundary(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final at = _exthAt(db);
  if (at == null) return const Mut('exth.boundary', Cert.unknown);
  final count = c.bytes.get32(at + 8);
  var p = at + 12;
  for (var i = 0; i < count && i < 1100 && p + 8 <= c.bytes.length; i++) {
    final type = c.bytes.get32(p);
    final len = c.bytes.get32(p + 4);
    if (len < 8) break;
    if ((type == 121 || type == 201 || type == 116) && len == 12) {
      c.bytes.put32(
        p + 8,
        r.pick([0, 1, db.count, db.count + 5, 0xFFFFFFFF, r.n(db.count + 1)]),
      );
      return Mut('exth.type-$type', Cert.unknown);
    }
    p += len;
  }
  return const Mut('exth.boundary', Cert.unknown);
}

// -------------------------------------------------------------------- text

Mut _palmDocGarbage(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final n = db.textRecords;
  if (n < 1) return const Mut('text.garbage', Cert.unknown);
  final i = 1 + r.n(n);
  final rec = db.rec(i);
  if (rec == null) return const Mut('text.garbage', Cert.unknown);
  final style = r.n(3);
  for (var p = rec.$1; p < rec.$2; p++) {
    c.bytes[p] = switch (style) {
      0 => r.n(256),
      1 => 0x80 + r.n(0x80),
      _ => r.chance(0.5) ? 0xC0 + r.n(0x40) : 0x20 + r.n(0x60),
    };
  }
  return const Mut('text.garbage', Cert.unknown);
}

/// The first text record starts with a PalmDOC back-reference, which has
/// nothing before it to copy from: the text cannot be decompressed. Certain
/// only when the book's text is that record (not a combined book, whose MOBI
/// 6 half is never read when the KF8 half is).
Mut _backReferenceFirst(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final rec = db.rec(1);
  if (rec == null || rec.$2 - rec.$1 < 4) {
    return const Mut('text.back-reference', Cert.unknown);
  }
  c.bytes[rec.$1] = 0x80 | r.n(0x40);
  c.bytes[rec.$1 + 1] = 0x08 | (r.n(0x1FF) << 3 & 0xFF);
  final certain =
      x.compression == MobiCodes.palmDoc &&
      (x.variant == _Variant.mobi6 ||
          x.variant == _Variant.kf8 ||
          x.variant == _Variant.palmDoc);
  return Mut('text.back-reference', certain ? Cert.reject : Cert.unknown);
}

Mut _trailingEntries(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final n = db.textRecords;
  if (n < 1) return const Mut('text.trailing-bytes', Cert.unknown);
  final rec = db.rec(1 + r.n(n));
  if (rec == null || rec.$2 <= rec.$1) {
    return const Mut('text.trailing-bytes', Cert.unknown);
  }
  c.bytes[rec.$2 - 1] = r.pick([0, 1, 0x7F, 0x80, 0xFF, 0x81, 0x03]);
  return const Mut('text.trailing-bytes', Cert.unknown);
}

Mut _huffDamage(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final huff = [...db.all('HUFF'), ...db.all('CDIC')];
  if (huff.isEmpty) return const Mut('huff.none', Cert.unknown);
  final rec = db.rec(r.pick(huff))!;
  final n = r.range(1, 8);
  for (var i = 0; i < n && rec.$2 > rec.$1; i++) {
    final at = rec.$1 + r.n(rec.$2 - rec.$1);
    c.bytes[at] = r.chance(0.5) ? r.n(256) : c.bytes[at] ^ (1 << r.n(8));
  }
  return const Mut('huff.bytes', Cert.unknown);
}

/// A CDIC phrase that decodes to itself: the dictionary recursion the reader
/// bounds by depth and by a code budget.
Mut _huffSelfReference(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final cdics = db.all('CDIC');
  if (cdics.isEmpty) return const Mut('huff.self-reference', Cert.unknown);
  final k = r.n(cdics.length);
  final rec = db.rec(cdics[k])!;
  final bits = c.bytes.get32(rec.$1 + 12);
  if (bits > 16) return const Mut('huff.self-reference', Cert.unknown);
  final total = c.bytes.get32(rec.$1 + 8);
  final per = 1 << bits;
  final inRecord = (total - k * per).clamp(0, per);
  if (inRecord < 1) return const Mut('huff.self-reference', Cert.unknown);
  final j = r.n(inRecord);
  final symbol = k * per + j;
  final entry = rec.$1 + c.bytes.get16(rec.$1 + 16 + 2 * j);
  if (entry + 4 > rec.$2) return const Mut('huff.self-reference', Cert.unknown);
  final length = c.bytes.get16(entry) & 0x7FFF;
  if (length < 2 || entry + 2 + length > rec.$2) {
    return const Mut('huff.self-reference', Cert.unknown);
  }
  final code = 511 - symbol;
  c.bytes.put16(entry, length);
  for (var i = 0; i + 1 < length; i += 2) {
    c.bytes[entry + 2 + i] = (code >> 1) & 0xFF;
    c.bytes[entry + 3 + i] = (code & 1) << 7;
  }
  return const Mut('huff.self-reference', Cert.unknown);
}

Mut _cdicBits(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final cdics = db.all('CDIC');
  if (cdics.isEmpty) return const Mut('huff.bits', Cert.unknown);
  final rec = db.rec(r.pick(cdics))!;
  c.bytes.put32(rec.$1 + 12, r.pick([0, 1, 7, 9, 16, 17, 31, 32, 0xFFFFFFFF]));
  if (r.chance(0.5)) c.bytes.put32(rec.$1 + 8, r.edge32());
  return const Mut('huff.bits', Cert.unknown);
}

Mut _noneCompressionShort(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final rec = db.rec(1);
  final r0 = db.rec(0);
  if (rec == null || r0 == null) {
    return const Mut('text.short-record', Cert.unknown);
  }
  // The next record starts earlier: every text record is shorter than the
  // record size says it should be.
  for (var i = 2; i < db.count && i < 2 + r.range(1, 4); i++) {
    c.bytes.put32(
      78 + 8 * i,
      (db.offs[i] - r.range(1, 50)).clamp(db.offs[i - 1], db.offs[i]),
    );
  }
  return const Mut('text.short-record', Cert.unknown);
}

// --------------------------------------------------------- indexes and KF8

Mut _indxDamage(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final recs = db.all('INDX');
  if (recs.isEmpty) return const Mut('indx.none', Cert.unknown);
  final rec = db.rec(r.pick(recs))!;
  final size = rec.$2 - rec.$1;
  switch (r.n(5)) {
    case 0:
      // Header fields: header length, entry counts, IDXT offset, encoding.
      final field = r.pick([
        4,
        8,
        12,
        16,
        20,
        24,
        28,
        32,
        36,
        180,
        184,
        188,
        192,
        196,
      ]);
      c.bytes.put32(rec.$1 + field, r.edge32());
      return Mut('indx.header-$field', Cert.unknown);
    case 1:
      // The TAGX table: a tag with zero values, a huge mask, a bad count.
      for (var i = 0; i < r.range(1, 6); i++) {
        c.bytes[rec.$1 + r.n(size)] = r.pick([0, 1, 0xFF, 0x80, 0x7F]);
      }
      return const Mut('indx.tagx', Cert.unknown);
    case 2:
      // Entry offsets (the IDXT) pointing outside or backwards.
      final idxt = c.bytes.get32(rec.$1 + 20);
      if (idxt > 0 && idxt + 8 <= size) {
        c.bytes.put16(rec.$1 + idxt + 4 + 2 * r.n(2), r.edge32());
      }
      return const Mut('indx.entry-offsets', Cert.unknown);
    case 3:
      for (var i = 0; i < r.range(1, 10); i++) {
        c.bytes[rec.$1 + r.n(size)] ^= 1 << r.n(8);
      }
      return const Mut('indx.bitflips', Cert.unknown);
    default:
      // Variable width values with a long continuation chain.
      final at = rec.$1 + r.n(size);
      for (var i = 0; i < 12 && at + i < rec.$2; i++) {
        c.bytes[at + i] = 0x7F;
      }
      return const Mut('indx.long-vwi', Cert.unknown);
  }
}

Mut _fdstDamage(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final recs = db.all('FDST');
  if (recs.isEmpty) return const Mut('fdst.none', Cert.unknown);
  final rec = db.rec(r.pick(recs))!;
  final size = rec.$2 - rec.$1;
  switch (r.n(4)) {
    case 0:
      c.bytes.put32(rec.$1 + 8, r.pick([0, 1, 1024, 1025, 100000, 0xFFFFFFFF]));
      return const Mut('fdst.count', Cert.unknown);
    case 1:
      c.bytes.put32(rec.$1 + 4, r.edge32());
      return const Mut('fdst.offset', Cert.unknown);
    case 2:
      if (size >= 20) {
        // A reversed range.
        final a = c.bytes.get32(rec.$1 + 12);
        final b = c.bytes.get32(rec.$1 + 16);
        c.bytes.put32(rec.$1 + 12, b);
        c.bytes.put32(rec.$1 + 16, a);
      }
      return const Mut('fdst.reversed', Cert.unknown);
    default:
      if (size >= 20) c.bytes.put32(rec.$1 + 16, r.edge32());
      return const Mut('fdst.range-end', Cert.unknown);
  }
}

/// KF8 skeleton and fragment tables: the numbers in the first INDX data
/// records (insert positions, lengths, part and sequence numbers).
Mut _kf8LinkDamage(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final recs = db.all('INDX');
  if (recs.length < 2) return const Mut('kf8.tables', Cert.unknown);
  final rec = db.rec(r.pick(recs))!;
  final size = rec.$2 - rec.$1;
  if (size < 200) return const Mut('kf8.tables', Cert.unknown);
  for (var i = 0; i < r.range(1, 5); i++) {
    final at = rec.$1 + 0xC0 + r.n(size - 0xC0);
    c.bytes[at] = r.pick([0, 1, 0x7F, 0x80, 0x81, 0xFF, r.n(256)]);
  }
  return const Mut('kf8.tables', Cert.unknown);
}

Mut _imageRecordDamage(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  final r0 = db.rec(0);
  if (r0 == null) return const Mut('images.records', Cert.unknown);
  // Image records start at the first image index of the MOBI header.
  final first = c.bytes.get32(r0.$1 + 16 + 92);
  final rec = db.rec(first);
  if (first < 1 || rec == null || rec.$2 <= rec.$1) {
    return const Mut('images.records', Cert.unknown);
  }
  switch (r.n(3)) {
    case 0:
      c.bytes.put32(rec.$1 + 16, r.edge32());
      c.bytes.put32(rec.$1 + 20, r.edge32());
    case 1:
      for (var p = rec.$1; p < rec.$2; p++) {
        c.bytes[p] = r.n(256);
      }
    default:
      c.bytes.put32(r0.$1 + 16 + 92, r.edge32());
  }
  return const Mut('images.records', Cert.unknown);
}

/// Any record replaced by random bytes of its own length (offsets stay
/// valid, so the file opens and the reader meets the damage mid-way).
Mut _overwriteRecord(Rng r, FuzzCase c, _Ctx x) {
  final db = _Db(c.bytes);
  if (db.count < 2) return const Mut('record.overwrite', Cert.unknown);
  final rec = db.rec(1 + r.n(db.count - 1));
  if (rec == null) return const Mut('record.overwrite', Cert.unknown);
  final mode = r.n(3);
  for (var p = rec.$1; p < rec.$2; p++) {
    c.bytes[p] = mode == 0
        ? r.n(256)
        : mode == 1
        ? 0
        : 0xFF;
  }
  return Mut('record.overwrite-$mode', Cert.unknown);
}
