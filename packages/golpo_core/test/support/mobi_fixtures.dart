/// Generated MOBI files for the MOBI container tests (add-companion-texts
/// task 2.7): a PalmDOC (LZ77) compressor, a minimal HUFF/CDIC table builder
/// and encoder, [buildMobi], which writes a valid MOBI 6 (optionally
/// combined with a KF8 part, or KF8 only) in code, and [buildKf8Content],
/// which builds the KF8 flows, FDST record and skeleton, fragment, NCX and
/// guide indexes from XHTML documents (task 2.24). No real book is used.
library;

import 'dart:convert';
import 'dart:typed_data';

/// Compression codes of the PalmDOC header.
abstract final class MobiCodes {
  static const none = 1;
  static const palmDoc = 2;
  static const huffCdic = 17480;
}

/// A tiny PNG, JPEG and GIF (magic numbers and a few bytes; never decoded).
final pngBytes = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0,
]);
final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 1, 2, 3]);
final gifBytes = Uint8List.fromList([...'GIF89a'.codeUnits, 1, 0, 1, 0, 0]);

/// Compresses [input] with PalmDOC's LZ77 variant: greedy back-references
/// of 3 to 10 bytes within 2047 bytes, space-plus-letter pairs, and literal
/// escapes for bytes 0x01 to 0x08 and 0x80 to 0xFF.
Uint8List palmDocCompress(List<int> input) {
  final out = BytesBuilder();
  var i = 0;
  final n = input.length;
  while (i < n) {
    var bestLength = 0;
    var bestDistance = 0;
    final from = i - 2047 < 0 ? 0 : i - 2047;
    for (var j = i - 1; j >= from; j--) {
      var k = 0;
      while (k < 10 && i + k < n && input[j + k] == input[i + k]) {
        k++;
      }
      if (k > bestLength) {
        bestLength = k;
        bestDistance = i - j;
        if (k == 10) break;
      }
    }
    if (bestLength >= 3) {
      final pair = 0x8000 | (bestDistance << 3) | (bestLength - 3);
      out
        ..addByte(pair >> 8)
        ..addByte(pair & 0xFF);
      i += bestLength;
      continue;
    }
    final c = input[i];
    if (c == 0x20 && i + 1 < n && input[i + 1] >= 0x40 && input[i + 1] < 0x80) {
      out.addByte(input[i + 1] ^ 0x80);
      i += 2;
    } else if (c == 0 || (c >= 9 && c < 0x80)) {
      out.addByte(c);
      i++;
    } else {
      // A literal run of up to 8 bytes that need escaping.
      var run = 1;
      while (run < 8 &&
          i + run < n &&
          ((input[i + run] >= 1 && input[i + run] <= 8) ||
              input[i + run] >= 0x80)) {
        run++;
      }
      out
        ..addByte(run)
        ..add(input.sublist(i, i + run));
      i += run;
    }
  }
  return out.toBytes();
}

/// One extra dictionary phrase of a [HuffCdicTable].
final class HuffPhrase {
  const HuffPhrase(this.text, {this.compressed = false});

  final String text;

  /// Stored HUFF-compressed (decoded recursively) rather than literally.
  final bool compressed;
}

/// A minimal HUFF/CDIC dictionary: uniform 9-bit codes, symbols 0 to 255
/// are the single bytes, symbols from 256 are [phrases]. Code `c` (9 bits)
/// names symbol `511 - c`. Half of the top bytes are marked non-terminal so
/// the decoder's length-table path is used too.
final class HuffCdicTable {
  HuffCdicTable({this.phrases = const [], this.bits = 8}) {
    for (var b = 0; b < 256; b++) {
      _entries.add((Uint8List.fromList([b]), true));
    }
    for (final p in phrases) {
      final bytes = utf8.encode(p.text);
      _entries.add(
        p.compressed
            ? (encode(bytes), false)
            : (Uint8List.fromList(bytes), true),
      );
      _texts.add((bytes, _entries.length - 1));
    }
  }

  final List<HuffPhrase> phrases;

  /// Bits of each CDIC record (phrases per CDIC record: `1 << bits`).
  final int bits;

  final List<(Uint8List, bool)> _entries = [];
  final List<(List<int>, int)> _texts = [];

  /// Encodes [input] greedily with the phrases defined so far.
  Uint8List encode(List<int> input) {
    final symbols = <int>[];
    var i = 0;
    while (i < input.length) {
      var best = -1;
      var bestLength = 0;
      for (final (bytes, symbol) in _texts) {
        if (bytes.length > bestLength &&
            i + bytes.length <= input.length &&
            _matches(input, i, bytes)) {
          best = symbol;
          bestLength = bytes.length;
        }
      }
      if (best >= 0) {
        symbols.add(best);
        i += bestLength;
      } else {
        symbols.add(input[i]);
        i++;
      }
    }
    return encodeSymbols(symbols);
  }

  /// Replaces the stored bytes of [symbol] (for hostile tables).
  void replaceEntry(int symbol, Uint8List bytes, {required bool literal}) {
    _entries[symbol] = (bytes, literal);
  }

  /// The 9-bit encoding of [symbols] as they are, no phrase matching.
  static Uint8List encodeSymbols(List<int> symbols) {
    final out = Uint8List((symbols.length * 9 + 7) ~/ 8);
    var pos = 0;
    for (final s in symbols) {
      final code = 511 - s;
      for (var b = 8; b >= 0; b--) {
        if ((code >> b) & 1 == 1) out[pos >> 3] |= 0x80 >> (pos & 7);
        pos++;
      }
    }
    return out;
  }

  static bool _matches(List<int> input, int at, List<int> bytes) {
    for (var k = 0; k < bytes.length; k++) {
      if (input[at + k] != bytes[k]) return false;
    }
    return true;
  }

  /// The HUFF record.
  Uint8List huffRecord() {
    final d = ByteData(24 + 1024 + 256);
    d
      ..setUint32(0, 0x48554646) // HUFF
      ..setUint32(4, 0x18)
      ..setUint32(8, 24)
      ..setUint32(12, 24 + 1024);
    for (var t = 0; t < 256; t++) {
      final term = t.isEven;
      d.setUint32(24 + 4 * t, (511 << 8) | (term ? 0x80 : 0) | 9);
    }
    // Code length 9: min code 0, max code 511.
    d
      ..setUint32(24 + 1024 + 8 * 8, 0)
      ..setUint32(24 + 1024 + 8 * 8 + 4, 511);
    return d.buffer.asUint8List();
  }

  /// The CDIC records.
  List<Uint8List> cdicRecords() {
    final per = 1 << bits;
    final out = <Uint8List>[];
    for (var start = 0; start < _entries.length; start += per) {
      final slice = _entries.sublist(
        start,
        start + per > _entries.length ? _entries.length : start + per,
      );
      final body = BytesBuilder();
      final offsets = <int>[];
      var at = 2 * slice.length;
      for (final (bytes, literal) in slice) {
        offsets.add(at);
        final h = ByteData(2)
          ..setUint16(0, bytes.length | (literal ? 0x8000 : 0));
        body
          ..add(h.buffer.asUint8List())
          ..add(bytes);
        at += 2 + bytes.length;
      }
      final head = ByteData(16 + 2 * slice.length)
        ..setUint32(0, 0x43444943) // CDIC
        ..setUint32(4, 0x10)
        ..setUint32(8, _entries.length)
        ..setUint32(12, bits);
      for (var k = 0; k < offsets.length; k++) {
        head.setUint16(16 + 2 * k, offsets[k]);
      }
      out.add(
        (BytesBuilder()
              ..add(head.buffer.asUint8List())
              ..add(body.toBytes()))
            .toBytes(),
      );
    }
    return out;
  }
}

/// The default phrases of a HUFF/CDIC fixture: one literal, one compressed
/// and one compressed phrase that refers to the compressed one (depth 2).
const defaultHuffPhrases = [
  HuffPhrase('the '),
  HuffPhrase('chapter', compressed: true),
  HuffPhrase('chapter of ', compressed: true),
];

/// Default HTML of a generated book: two chapters split by a page break,
/// long enough for several 4096-byte records, with non-ASCII letters so a
/// UTF-8 character crosses record boundaries.
String generatedHtml({int paragraphs = 120}) {
  final b = StringBuffer('<html><head><guide></guide></head><body>');
  for (var ch = 1; ch <= 2; ch++) {
    b.write('<h1>Chapter $ch</h1>');
    for (var p = 0; p < paragraphs ~/ 2; p++) {
      b.write(
        '<p>Paragraph $p of the chapter of the harbour, café and naïve '
        'smörgåsbord — “quoted”.</p>',
      );
    }
    if (ch == 1) b.write('<mbp:pagebreak/>');
  }
  b.write('</body></html>');
  return b.toString();
}

/// The text bytes of [html] in [encoding] (65001 UTF-8, 1252 Latin-1
/// subset: characters above 0xFF become '?').
Uint8List encodeMobiText(String html, int encoding) => encoding == 65001
    ? Uint8List.fromList(utf8.encode(html))
    : Uint8List.fromList([
        for (final c in html.runes)
          switch (c) {
            0x2014 => 0x97,
            0x201C => 0x93,
            0x201D => 0x94,
            < 0x100 => c,
            _ => 0x3F,
          },
      ]);

/// Absolute record indexes the headers refer to.
final class _Layout {
  int firstImage = -1;
  int indx = -1;
  int flis = -1;
  int fcis = -1;
  int huff = -1;
  int kf8Base = -1;
  int kf8Huff = -1;
  int fdst = -1;
  int skeleton = -1;
  int fragment = -1;
  int guide = -1;
}

/// Lays out the index records of [kf8] from record [next] (skeleton,
/// fragment, NCX, guide, as [_kf8IndexRecords] writes them) and returns the
/// record after them.
int _kf8Indexes(Kf8Content kf8, _Layout layout, int next) {
  var at = next;
  layout.skeleton = at;
  at += kf8.skeleton.length;
  layout.fragment = at;
  at += kf8.fragments.length;
  if (kf8.ncx != null) {
    layout.indx = at;
    at += kf8.ncx!.length;
  }
  if (kf8.guide != null) {
    layout.guide = at;
    at += kf8.guide!.length;
  }
  return at;
}

List<Uint8List> _kf8IndexRecords(Kf8Content kf8) => [
  ...kf8.skeleton,
  ...kf8.fragments,
  ...?kf8.ncx,
  ...?kf8.guide,
];

/// Splits [text] into records of [recordSize], compresses each and appends
/// the trailing entries [extraFlags] asks for.
List<Uint8List> _textRecords(
  Uint8List text,
  int recordSize,
  int compression,
  int extraFlags,
  HuffCdicTable? huff,
) {
  final out = <Uint8List>[];
  for (var at = 0; at < text.length; at += recordSize) {
    final end = at + recordSize > text.length ? text.length : at + recordSize;
    final chunk = text.sublist(at, end);
    final body = switch (compression) {
      MobiCodes.palmDoc => palmDocCompress(chunk),
      MobiCodes.huffCdic => huff!.encode(chunk),
      _ => chunk,
    };
    final b = BytesBuilder()..add(body);
    if (extraFlags & 1 != 0) {
      var overlap = 0;
      while (overlap < 3 &&
          end + overlap < text.length &&
          text[end + overlap] & 0xC0 == 0x80) {
        overlap++;
      }
      b
        ..add(text.sublist(end, end + overlap))
        ..addByte(overlap);
    }
    for (var bit = 15; bit >= 1; bit--) {
      if (extraFlags & (1 << bit) != 0) {
        final payload = List.filled(bit % 3 + 1, 0xA0 + bit);
        b
          ..add(payload)
          ..addByte((payload.length + 1) | 0x80);
      }
    }
    out.add(b.toBytes());
  }
  return out;
}

Uint8List _exth(List<(int, List<int>)> records) {
  final body = BytesBuilder();
  for (final (type, data) in records) {
    final h = ByteData(8)
      ..setUint32(0, type)
      ..setUint32(4, 8 + data.length);
    body
      ..add(h.buffer.asUint8List())
      ..add(data);
  }
  final raw = body.toBytes();
  final pad = (4 - (12 + raw.length) % 4) % 4;
  final head = ByteData(12)
    ..setUint32(0, 0x45585448) // EXTH
    ..setUint32(4, 12 + raw.length + pad)
    ..setUint32(8, records.length);
  return (BytesBuilder()
        ..add(head.buffer.asUint8List())
        ..add(raw)
        ..add(Uint8List(pad)))
      .toBytes();
}

List<int> _u32(int v) => [
  v >> 24 & 0xFF,
  v >> 16 & 0xFF,
  v >> 8 & 0xFF,
  v & 0xFF,
];

Uint8List _record0({
  required int compression,
  required int textLength,
  required int textRecords,
  required int recordSize,
  required int encryption,
  required int encoding,
  required int version,
  required int headerLength,
  required String title,
  required List<(int, List<int>)> exth,
  required int extraFlags,
  required int firstNonBook,
  required int firstImage,
  required int huff,
  required int huffCount,
  required int indx,
  required int flis,
  required int fcis,
  required int fdst,
  int fdstCount = 1,
  int fragment = -1,
  int skeleton = -1,
  int guide = -1,
}) {
  final exthBytes = exth.isEmpty ? Uint8List(0) : _exth(exth);
  final titleBytes = encodeMobiText(title, encoding);
  final nameOffset = 16 + headerLength + exthBytes.length;
  final total = nameOffset + titleBytes.length + 2;
  final padded = total + (4 - total % 4) % 4;
  final r = Uint8List(padded);
  final d = ByteData.sublistView(r);
  void u32(int at, int v) {
    if (at + 4 <= 16 + headerLength) d.setUint32(at, v & 0xFFFFFFFF);
  }

  d
    ..setUint16(0, compression)
    ..setUint32(4, textLength)
    ..setUint16(8, textRecords)
    ..setUint16(10, recordSize)
    ..setUint16(12, encryption);
  r.setRange(16, 20, 'MOBI'.codeUnits);
  u32(20, headerLength);
  u32(24, 2);
  u32(28, encoding);
  u32(32, 0x1234);
  u32(36, version);
  for (var at = 40; at < 80; at += 4) {
    u32(at, 0xFFFFFFFF);
  }
  u32(80, firstNonBook);
  u32(84, nameOffset);
  u32(88, titleBytes.length);
  u32(92, 9); // English
  u32(104, version);
  u32(108, firstImage < 0 ? 0xFFFFFFFF : firstImage);
  u32(112, huff < 0 ? 0 : huff);
  u32(116, huffCount);
  u32(128, exth.isEmpty ? 0 : 0x50);
  u32(164, 0xFFFFFFFF);
  u32(168, 0xFFFFFFFF);
  if (version >= 8) {
    u32(0xC0, fdst < 0 ? 0xFFFFFFFF : fdst);
    u32(0xC4, fdst < 0 ? 0 : fdstCount);
  } else if (16 + headerLength >= 196) {
    d
      ..setUint16(192, 1)
      ..setUint16(194, textRecords);
  }
  // 196 (0xC4) is the FDST flow count in a KF8 header, written above.
  if (version < 8) u32(196, 1);
  if (version < 8) {
    u32(200, fcis < 0 ? 0xFFFFFFFF : fcis);
    u32(208, flis < 0 ? 0xFFFFFFFF : flis);
  }
  if (16 + headerLength >= 0xF4) d.setUint16(0xF2, extraFlags);
  u32(0xF4, indx < 0 ? 0xFFFFFFFF : indx);
  u32(0xF8, fragment < 0 ? 0xFFFFFFFF : fragment);
  u32(0xFC, skeleton < 0 ? 0xFFFFFFFF : skeleton);
  u32(0x100, 0xFFFFFFFF);
  u32(0x104, guide < 0 ? 0xFFFFFFFF : guide);
  r
    ..setRange(16 + headerLength, nameOffset, exthBytes)
    ..setRange(nameOffset, nameOffset + titleBytes.length, titleBytes);
  return r;
}

/// A valid generated MOBI file.
///
/// * [compression] is a [MobiCodes] value (any other value is written as
///   given, for the unsupported case);
/// * [extraFlags] adds trailing entries to every text record (bit 0 the
///   multibyte overlap, others size-prefixed entries);
/// * [images] become image records after the text (and the HUFF/CDIC
///   records); [cover] is written as EXTH 201;
/// * [kf8Html] adds a KF8 part after a BOUNDARY record (EXTH 121);
///   [kf8Only] writes a KF8-only file with [html] as its text;
/// * [kf8] (task 2.24) is real KF8 content ([buildKf8Content]): with
///   [kf8Only] it is the whole book, otherwise it is the KF8 part after a
///   BOUNDARY record, and [html] the MOBI 6 part; [kf8FirstImage] is what
///   the KF8 header of a combined file says its first image record is
///   (null: the MOBI 6 header's absolute value; -1: none);
/// * [indxRecords] are the NCX index records (main, data, CNCX; see
///   [buildNcxIndex]) the header's INDX field names; [indx] alone writes
///   one placeholder record;
/// * [mobiHeaderLength] is the MOBI header's declared length (232 for
///   MOBI 6 and 264 for KF8 by default; longer is allowed).
Uint8List buildMobi({
  String? html,
  int compression = MobiCodes.palmDoc,
  int encoding = 65001,
  int encryption = 0,
  String title = 'Generated Book',
  List<String> authors = const ['A. Writer'],
  String? language = 'en',
  int extraFlags = 0,
  int recordSize = 4096,
  List<Uint8List> images = const [],
  int? cover,
  bool indx = false,
  List<Uint8List>? indxRecords,
  String? kf8Html,
  bool kf8Only = false,
  int? mobiHeaderLength,
  List<HuffPhrase> huffPhrases = defaultHuffPhrases,
  List<(int, List<int>)> extraExth = const [],
  Kf8Content? kf8,
  int? kf8FirstImage,
}) {
  final huff = compression == MobiCodes.huffCdic
      ? HuffCdicTable(phrases: huffPhrases)
      : null;
  final text = kf8 != null && kf8Only
      ? kf8.text
      : encodeMobiText(html ?? generatedHtml(), encoding);
  final records = <Uint8List>[];
  final layout = _Layout();

  List<(int, List<int>)> exth({int? boundary}) => [
    for (final a in authors) (100, utf8.encode(a)),
    if (language != null) (524, utf8.encode(language)),
    if (cover != null) (201, _u32(cover)),
    (503, encodeMobiText(title, encoding)),
    if (boundary != null) (121, _u32(boundary)),
    ...extraExth,
  ];

  final version = kf8Only ? 8 : 6;
  final textRecs = _textRecords(
    text,
    recordSize,
    compression,
    extraFlags,
    huff,
  );
  // Indexes: record 0, text, HUFF/CDIC, images, INDX, FLIS, FCIS, ...
  var next = 1 + textRecs.length;
  final huffRecs = huff == null
      ? const <Uint8List>[]
      : [huff.huffRecord(), ...huff.cdicRecords()];
  if (huff != null) {
    layout.huff = next;
    next += huffRecs.length;
  }
  if (images.isNotEmpty) {
    layout.firstImage = next;
    next += images.length;
  }
  if (indxRecords != null) {
    layout.indx = next;
    next += indxRecords.length;
  } else if (indx) {
    layout.indx = next++;
  }
  if (!kf8Only) {
    layout
      ..flis = next++
      ..fcis = next++;
  } else {
    if (kf8 != null) next = _kf8Indexes(kf8, layout, next);
    layout.fdst = next++;
  }
  Uint8List? kf8Record0;
  List<Uint8List> kf8Text = const [];
  List<Uint8List> kf8Huff = const [];
  final kf8Layout = _Layout();
  if ((kf8Html != null || kf8 != null) && !kf8Only) {
    next++; // BOUNDARY
    layout.kf8Base = next;
    final kText = kf8?.text ?? encodeMobiText(kf8Html!, encoding);
    final kHuff = huff == null ? null : HuffCdicTable(phrases: huffPhrases);
    kf8Text = _textRecords(kText, recordSize, compression, extraFlags, kHuff);
    kf8Huff = kHuff == null
        ? const []
        : [kHuff.huffRecord(), ...kHuff.cdicRecords()];
    final kHuffAt = kHuff == null ? -1 : 1 + kf8Text.length;
    var kNext = 1 + kf8Text.length + kf8Huff.length;
    if (kf8 != null) kNext = _kf8Indexes(kf8, kf8Layout, kNext);
    final fdst = kNext;
    kf8Record0 = _record0(
      compression: compression,
      textLength: kText.length,
      textRecords: kf8Text.length,
      recordSize: recordSize,
      encryption: encryption,
      encoding: encoding,
      version: 8,
      headerLength: mobiHeaderLength ?? 264,
      title: title,
      exth: exth(),
      extraFlags: extraFlags,
      firstNonBook: 1 + kf8Text.length,
      firstImage: kf8FirstImage ?? layout.firstImage,
      huff: kHuffAt,
      huffCount: kf8Huff.length,
      indx: kf8Layout.indx,
      flis: -1,
      fcis: -1,
      fdst: fdst,
      fdstCount: kf8?.flowCount ?? 1,
      fragment: kf8Layout.fragment,
      skeleton: kf8Layout.skeleton,
      guide: kf8Layout.guide,
    );
  }
  records
    ..add(
      _record0(
        compression: compression,
        textLength: text.length,
        textRecords: textRecs.length,
        recordSize: recordSize,
        encryption: encryption,
        encoding: encoding,
        version: version,
        headerLength: mobiHeaderLength ?? (kf8Only ? 264 : 232),
        title: title,
        exth: exth(boundary: layout.kf8Base < 0 ? null : layout.kf8Base),
        extraFlags: extraFlags,
        firstNonBook: 1 + textRecs.length,
        firstImage: layout.firstImage,
        huff: layout.huff,
        huffCount: huffRecs.length,
        indx: layout.indx,
        flis: layout.flis,
        fcis: layout.fcis,
        fdst: layout.fdst,
        fdstCount: kf8 != null && kf8Only ? kf8.flowCount : 1,
        fragment: layout.fragment,
        skeleton: layout.skeleton,
        guide: layout.guide,
      ),
    )
    ..addAll(textRecs)
    ..addAll(huffRecs)
    ..addAll(images);
  if (indxRecords != null) {
    records.addAll(indxRecords);
  } else if (indx) {
    records.add(Uint8List.fromList([...'INDX'.codeUnits, 0, 0, 0, 0xC0]));
  }
  if (!kf8Only) {
    records
      ..add(Uint8List.fromList([...'FLIS'.codeUnits, 0, 0, 0, 8]))
      ..add(Uint8List.fromList([...'FCIS'.codeUnits, 0, 0, 0, 20]));
  } else if (kf8 != null) {
    records
      ..addAll(_kf8IndexRecords(kf8))
      ..add(kf8.fdst);
  } else {
    records.add(Uint8List.fromList([...'FDST'.codeUnits, 0, 0, 0, 12]));
  }
  if (kf8Record0 != null) {
    records
      ..add(Uint8List.fromList('BOUNDARY'.codeUnits))
      ..add(kf8Record0)
      ..addAll(kf8Text)
      ..addAll(kf8Huff)
      ..addAll(kf8 == null ? const [] : _kf8IndexRecords(kf8))
      ..add(
        kf8?.fdst ?? Uint8List.fromList([...'FDST'.codeUnits, 0, 0, 0, 12]),
      );
  }
  records.add(Uint8List.fromList([0xE9, 0x8E, 0x0D, 0x0A]));
  return palmDatabase(records, name: title);
}

/// A PalmDB file of [records] with [type] (`BOOKMOBI` by default).
Uint8List palmDatabase(
  List<Uint8List> records, {
  String name = 'Generated Book',
  String type = 'BOOKMOBI',
}) {
  final listEnd = 78 + 8 * records.length + 2;
  final head = ByteData(listEnd);
  final nameBytes = latin1.encode(
    name
        .replaceAll(RegExp('[^ -~]'), '_')
        .padRight(1)
        .substring(0, name.length > 31 ? 31 : name.length),
  );
  for (var i = 0; i < nameBytes.length; i++) {
    head.setUint8(i, nameBytes[i]);
  }
  for (var i = 0; i < 8; i++) {
    head.setUint8(60 + i, type.codeUnitAt(i));
  }
  head.setUint16(76, records.length);
  var at = listEnd;
  for (var i = 0; i < records.length; i++) {
    head
      ..setUint32(78 + 8 * i, at)
      ..setUint32(78 + 8 * i + 4, 2 * i);
    at += records[i].length;
  }
  final out = BytesBuilder()..add(head.buffer.asUint8List());
  for (final r in records) {
    out.add(r);
  }
  return out.toBytes();
}

/// A bare PalmDOC (`TEXtREAd`) book of [text]: record 0 holds only the
/// 16-byte PalmDOC header.
Uint8List palmDocBook(String text, {int compression = MobiCodes.palmDoc}) {
  final bytes = encodeMobiText(text, 1252);
  final recs = _textRecords(bytes, 4096, compression, 0, null);
  final r0 = ByteData(16)
    ..setUint16(0, compression)
    ..setUint32(4, bytes.length)
    ..setUint16(8, recs.length)
    ..setUint16(10, 4096);
  return palmDatabase(
    [r0.buffer.asUint8List(), ...recs],
    name: 'PalmDOC Book',
    type: 'TEXtREAd',
  );
}

/// The absolute file offset of record [index] of a PalmDB file.
int recordOffset(Uint8List file, int index) =>
    ByteData.sublistView(file).getUint32(78 + 8 * index);

/// A copy of [file] with [edit] applied to a [ByteData] over the copy.
Uint8List patched(Uint8List file, void Function(ByteData d) edit) {
  final copy = Uint8List.fromList(file);
  edit(ByteData.sublistView(copy));
  return copy;
}

/// A forward variable-width integer (7 bits a byte, the last byte marked by
/// its high bit), as INDX entries and CNCX labels store them.
List<int> forwardVwi(int value) {
  final groups = <int>[value & 0x7F];
  for (var v = value >> 7; v > 0; v >>= 7) {
    groups.insert(0, v & 0x7F);
  }
  groups[groups.length - 1] |= 0x80;
  return groups;
}

/// The NCX index records of a MOBI 6 table of contents: a main INDX record
/// with a TAGX table (tags 1 offset, 2 length, 3 label, 4 depth, one control
/// byte), one data INDX record with an IDXT table and one CNCX record with
/// the labels. [entries] are (byte offset, title, depth).
List<Uint8List> buildNcxIndex(
  List<(int, String, int)> entries, {
  int encoding = 65001,
}) {
  const headerLength = 0xC0;
  final cncx = BytesBuilder();
  final labelAt = <int>[];
  for (final (_, title, _) in entries) {
    labelAt.add(cncx.length);
    final bytes = encodeMobiText(title, encoding);
    cncx
      ..add(forwardVwi(bytes.length))
      ..add(bytes);
  }

  Uint8List header(int length, {int idxt = 0, int count = 0}) {
    final h = ByteData(length);
    for (var i = 0; i < 4; i++) {
      h.setUint8(i, 'INDX'.codeUnitAt(i));
    }
    h
      ..setUint32(4, headerLength)
      ..setUint32(20, idxt)
      ..setUint32(24, count)
      ..setUint32(28, encoding);
    return h.buffer.asUint8List();
  }

  final tagx = <int>[
    ...'TAGX'.codeUnits,
    ..._u32(12 + 5 * 4),
    ..._u32(1),
    1, 1, 0x01, 0, //
    2, 1, 0x02, 0,
    3, 1, 0x04, 0,
    4, 1, 0x08, 0,
    0, 0, 0, 1,
  ];
  final main = header(headerLength, count: 1);
  ByteData.sublistView(main)
    ..setUint32(36, entries.length)
    ..setUint32(52, 1);

  final body = BytesBuilder()..add(Uint8List(headerLength));
  final starts = <int>[];
  for (var i = 0; i < entries.length; i++) {
    final (offset, title, depth) = entries[i];
    starts.add(body.length);
    final name = i.toString().padLeft(3, '0').codeUnits;
    body
      ..addByte(name.length)
      ..add(name)
      ..addByte(0x0F)
      ..add(forwardVwi(offset))
      ..add(forwardVwi(title.length))
      ..add(forwardVwi(labelAt[i]))
      ..add(forwardVwi(depth));
  }
  final idxt = body.length;
  body.add('IDXT'.codeUnits);
  for (final s in starts) {
    body.add([s >> 8 & 0xFF, s & 0xFF]);
  }
  final data = body.toBytes()
    ..setRange(
      0,
      headerLength,
      header(headerLength, idxt: idxt, count: entries.length),
    );
  return [
    Uint8List.fromList([...main, ...tagx]),
    data,
    cncx.toBytes(),
  ];
}

/// [template] with its link placeholders filled in: `{{at:x}}` marks byte
/// offset `x` (and is removed), `{{pos:x}}` becomes that offset as ten
/// digits, the way MOBI writers spell `filepos`. Offsets count bytes of the
/// text in [encoding].
String withFilepos(String template, {int encoding = 65001}) {
  final marker = RegExp(r'\{\{(at|pos):([A-Za-z0-9_-]+)\}\}');
  final out = StringBuffer();
  final at = <String, int>{};
  var bytes = 0;
  var last = 0;
  for (final m in marker.allMatches(template)) {
    final chunk = template.substring(last, m.start);
    out.write(chunk);
    bytes += encodeMobiText(chunk, encoding).length;
    if (m.group(1) == 'at') {
      at[m.group(2)!] = bytes;
    } else {
      out.write('{{P:${m.group(2)}}}');
      bytes += 10;
    }
    last = m.end;
  }
  out.write(template.substring(last));
  return out.toString().replaceAllMapped(
    RegExp(r'\{\{P:([A-Za-z0-9_-]+)\}\}'),
    (m) => at[m.group(1)!]!.toString().padLeft(10, '0'),
  );
}

/// The byte offset of the first [needle] in [html] encoded in [encoding].
int byteOffsetOf(String html, String needle, {int encoding = 65001}) =>
    encodeMobiText(html.substring(0, html.indexOf(needle)), encoding).length;

/// Base-32 digits (`0`-`9`, `A`-`V`) of [value], at least [width] wide, as
/// KF8 `kindle:` references spell numbers.
String kindleBase32(int value, [int width = 4]) {
  const digits = '0123456789ABCDEFGHIJKLMNOPQRSTUV';
  final out = <String>[];
  var v = value;
  do {
    out.insert(0, digits[v % 32]);
    v ~/= 32;
  } while (v > 0);
  return out.join().padLeft(width, '0');
}

/// The INDX records of an index: a main record with a TAGX table of
/// [tagx] (tag, values per entry; one control byte), one data record with
/// [entries] (name, tag values) and, when there are [labels], one CNCX
/// record of them. [labelOffsets] receives each label's CNCX offset.
List<Uint8List> buildIndxRecords(
  List<(String, Map<int, List<int>>)> entries, {
  required List<(int, int)> tagx,
  List<String> labels = const [],
  int encoding = 65001,
}) {
  const headerLength = 0xC0;
  final cncx = BytesBuilder();
  for (final l in labels) {
    final bytes = encodeMobiText(l, encoding);
    cncx
      ..add(forwardVwi(bytes.length))
      ..add(bytes);
  }

  Uint8List header({int idxt = 0, int count = 0}) {
    final h = ByteData(headerLength);
    for (var i = 0; i < 4; i++) {
      h.setUint8(i, 'INDX'.codeUnitAt(i));
    }
    h
      ..setUint32(4, headerLength)
      ..setUint32(20, idxt)
      ..setUint32(24, count)
      ..setUint32(28, encoding);
    return h.buffer.asUint8List();
  }

  final tagxBytes = <int>[
    ...'TAGX'.codeUnits,
    ..._u32(12 + (tagx.length + 1) * 4),
    ..._u32(1),
    for (var i = 0; i < tagx.length; i++) ...[
      tagx[i].$1,
      tagx[i].$2,
      1 << i,
      0,
    ],
    0, 0, 0, 1, //
  ];
  final main = header(count: 1);
  ByteData.sublistView(main)
    ..setUint32(36, entries.length)
    ..setUint32(52, labels.isEmpty ? 0 : 1);

  final body = BytesBuilder()..add(Uint8List(headerLength));
  final starts = <int>[];
  for (final (name, tags) in entries) {
    starts.add(body.length);
    final nameBytes = name.codeUnits;
    var control = 0;
    for (var i = 0; i < tagx.length; i++) {
      if (tags.containsKey(tagx[i].$1)) control |= 1 << i;
    }
    body
      ..addByte(nameBytes.length)
      ..add(nameBytes)
      ..addByte(control);
    for (final (tag, _) in tagx) {
      for (final v in tags[tag] ?? const <int>[]) {
        body.add(forwardVwi(v));
      }
    }
  }
  final idxt = body.length;
  body.add('IDXT'.codeUnits);
  for (final s in starts) {
    body.add([s >> 8 & 0xFF, s & 0xFF]);
  }
  final data = body.toBytes()
    ..setRange(0, headerLength, header(idxt: idxt, count: entries.length));
  return [
    Uint8List.fromList([...main, ...tagxBytes]),
    data,
    if (labels.isNotEmpty) cncx.toBytes(),
  ];
}

/// The KF8 content of a generated book: the text of every flow, the FDST
/// record and the skeleton, fragment, NCX and guide index records, built in
/// code from XHTML [files] (see [buildKf8Content]).
final class Kf8Content {
  Kf8Content._({
    required this.text,
    required this.fdst,
    required this.flowCount,
    required this.skeleton,
    required this.fragments,
    required this.ncx,
    required this.guide,
    required this.positions,
  });

  /// Flow 0 (the skeletons and fragments) then the other flows.
  final Uint8List text;
  final Uint8List fdst;
  final int flowCount;
  final List<Uint8List> skeleton;
  final List<Uint8List> fragments;
  final List<Uint8List>? ncx;
  final List<Uint8List>? guide;

  /// The position of each `{{at:name}}` mark.
  final Map<String, int> positions;

  /// Copies with one index replaced (for hostile cases).
  Kf8Content copyWith({
    Uint8List? text,
    Uint8List? fdst,
    List<Uint8List>? skeleton,
    List<Uint8List>? fragments,
    List<Uint8List>? ncx,
  }) => Kf8Content._(
    text: text ?? this.text,
    fdst: fdst ?? this.fdst,
    flowCount: flowCount,
    skeleton: skeleton ?? this.skeleton,
    fragments: fragments ?? this.fragments,
    ncx: ncx ?? this.ncx,
    guide: guide,
    positions: positions,
  );
}

/// The skeleton entries of [Kf8Content]: (name, fragment count, position,
/// length).
typedef Kf8SkeletonSpec = (String, int, int, int);

/// The fragment entries: (insert position, selector, part, sequence,
/// start, length).
typedef Kf8FragmentSpec = (int, String, int, int, int, int);

/// The skeleton index records of [entries].
List<Uint8List> buildKf8SkeletonIndex(List<Kf8SkeletonSpec> entries) =>
    buildIndxRecords(
      [
        for (final (name, count, pos, len) in entries)
          (
            name,
            {
              1: [count],
              6: [pos, len],
            },
          ),
      ],
      tagx: const [(1, 1), (6, 2)],
    );

/// The fragment index records of [entries]; selectors go to the CNCX.
List<Uint8List> buildKf8FragmentIndex(List<Kf8FragmentSpec> entries) {
  final labels = <String>[];
  final offsets = <int>[];
  var at = 0;
  for (final (_, selector, _, _, _, _) in entries) {
    labels.add(selector);
    offsets.add(at);
    final n = utf8.encode(selector).length;
    at += forwardVwi(n).length + n;
  }
  return buildIndxRecords(
    [
      for (var i = 0; i < entries.length; i++)
        (
          entries[i].$1.toString().padLeft(10, '0'),
          {
            2: [offsets[i]],
            3: [entries[i].$3],
            4: [entries[i].$4],
            6: [entries[i].$5, entries[i].$6],
          },
        ),
    ],
    tagx: const [(2, 1), (3, 1), (4, 1), (6, 2)],
    labels: labels,
  );
}

/// The KF8 content of [files], XHTML documents with marks:
/// * `{{at:name}}` marks a position (and is removed);
/// * `{{pos:name}}` becomes `kindle:pos:fid:XXXX:off:YYYYYYYYYY` for it;
/// * `{{frag}}` splits the body content into another fragment there (each
///   file's body content is one fragment otherwise; [fragmentBytes] also
///   splits it every so many bytes).
/// [flows] become flows 1, 2, ... (CSS, SVG). [ncx] entries are (mark,
/// title, depth), by `pos_fid` (tag 6), or by `pos` (tag 1) with
/// [ncxByPosition]; [guideToc] names the mark of the guide's contents page.
Kf8Content buildKf8Content({
  required List<String> files,
  List<String> flows = const [],
  List<(String, String, int)> ncx = const [],
  bool ncxByPosition = false,
  String? guideToc,
  int fragmentBytes = 0,
  int encoding = 65001,
}) {
  const placeholder = 'kindle:pos:fid:0000:off:0000000000';
  final mark = RegExp(r'\{\{(at|pos):([A-Za-z0-9_-]+)\}\}|\{\{frag\}\}');
  final docs = <Uint8List>[];
  final marks = <String, int>{}; // name -> absolute position
  final refs = <(int file, int offset, String name)>[];
  final fragmentStarts = <List<int>>[];
  final skeletonLength = <int>[];
  final fileStart = <int>[];
  final bodyRange = <(int, int)>[];
  var cursor = 0;
  for (var f = 0; f < files.length; f++) {
    final out = BytesBuilder();
    final splits = <int>[];
    var last = 0;
    final t = files[f];
    for (final m in mark.allMatches(t)) {
      out.add(encodeMobiText(t.substring(last, m.start), encoding));
      if (m.group(1) == 'at') {
        marks[m.group(2)!] = cursor + out.length;
      } else if (m.group(1) == 'pos') {
        refs.add((f, out.length, m.group(2)!));
        out.add(placeholder.codeUnits);
      } else {
        splits.add(out.length);
      }
      last = m.end;
    }
    out.add(encodeMobiText(t.substring(last), encoding));
    final bytes = out.toBytes();
    final s = latin1.decode(bytes);
    final open = RegExp('<body[^>]*>').firstMatch(s);
    final from = open == null ? 0 : open.end;
    final closeAt = s.lastIndexOf('</body>');
    final to = closeAt < from ? bytes.length : closeAt;
    final cuts = <int>{
      from,
      for (final x in splits)
        if (x > from && x < to) x,
      if (fragmentBytes > 0)
        for (var x = from + fragmentBytes; x < to; x += fragmentBytes) x,
    }.toList()..sort();
    if (to == from) cuts.clear();
    docs.add(bytes);
    fileStart.add(cursor);
    fragmentStarts.add(cuts);
    bodyRange.add((from, to));
    skeletonLength.add(bytes.length - (to - from));
    cursor += bytes.length;
  }

  // Fragment table: (insert position, file, start in the file, length).
  final table = <(int, int, int, int)>[];
  for (var f = 0; f < files.length; f++) {
    final cuts = fragmentStarts[f];
    final (_, to) = bodyRange[f];
    for (var i = 0; i < cuts.length; i++) {
      final end = i + 1 < cuts.length ? cuts[i + 1] : to;
      table.add((fileStart[f] + cuts[i], f, cuts[i], end - cuts[i]));
    }
  }
  (int, int) fidOf(int position) {
    for (var j = 0; j < table.length; j++) {
      final (insert, _, _, length) = table[j];
      if (position >= insert && position < insert + length) {
        return (j, position - insert);
      }
    }
    throw StateError('position $position is in no fragment');
  }

  for (final (f, offset, name) in refs) {
    final at = marks[name];
    if (at == null) throw StateError('no mark $name');
    final (fid, off) = fidOf(at);
    final link =
        'kindle:pos:fid:${kindleBase32(fid)}:off:${kindleBase32(off, 10)}';
    docs[f].setRange(offset, offset + placeholder.length, link.codeUnits);
  }

  // Flow 0: each file's skeleton, then its fragments.
  final flow0 = BytesBuilder();
  final skeletons = <Kf8SkeletonSpec>[];
  final fragments = <Kf8FragmentSpec>[];
  for (var f = 0; f < files.length; f++) {
    final (from, to) = bodyRange[f];
    final d = docs[f];
    final skeletonAt = flow0.length;
    flow0
      ..add(d.sublist(0, from))
      ..add(d.sublist(to));
    final cuts = fragmentStarts[f];
    skeletons.add((
      'SKEL${f.toString().padLeft(10, '0')}',
      cuts.length,
      skeletonAt,
      skeletonLength[f],
    ));
    for (var j = 0; j < table.length; j++) {
      final (insert, file, start, length) = table[j];
      if (file != f) continue;
      flow0.add(d.sublist(start, start + length));
      fragments.add((insert, "P-//*[@aid='$j']", f, j, start - from, length));
    }
  }
  final all = BytesBuilder()..add(flow0.toBytes());
  final ranges = <(int, int)>[(0, all.length)];
  for (final css in flows) {
    final start = all.length;
    all.add(encodeMobiText(css, encoding));
    ranges.add((start, all.length));
  }
  final fdst = ByteData(12 + 8 * ranges.length);
  for (var i = 0; i < 4; i++) {
    fdst.setUint8(i, 'FDST'.codeUnitAt(i));
  }
  fdst
    ..setUint32(4, 12)
    ..setUint32(8, ranges.length);
  for (var i = 0; i < ranges.length; i++) {
    fdst
      ..setUint32(12 + 8 * i, ranges[i].$1)
      ..setUint32(16 + 8 * i, ranges[i].$2);
  }

  List<Uint8List>? ncxRecords;
  if (ncx.isNotEmpty) {
    final labels = [for (final (_, title, _) in ncx) title];
    final offsets = <int>[];
    var at = 0;
    for (final l in labels) {
      offsets.add(at);
      final n = encodeMobiText(l, encoding).length;
      at += forwardVwi(n).length + n;
    }
    final fids = [
      for (final (mark, _, _) in ncx)
        switch (fidOf(marks[mark]!)) {
          (final fid, final off) => [fid, off],
        },
    ];
    ncxRecords = buildIndxRecords(
      [
        for (var i = 0; i < ncx.length; i++)
          (
            i.toString().padLeft(3, '0'),
            {
              if (ncxByPosition) 1: [marks[ncx[i].$1]!],
              3: [offsets[i]],
              4: [ncx[i].$3],
              if (!ncxByPosition) 6: fids[i],
            },
          ),
      ],
      tagx: const [(1, 1), (3, 1), (4, 1), (6, 2)],
      labels: labels,
      encoding: encoding,
    );
  }
  List<Uint8List>? guideRecords;
  if (guideToc != null) {
    final (fid, off) = fidOf(marks[guideToc]!);
    guideRecords = buildIndxRecords(
      [
        (
          'toc',
          {
            1: [0],
            6: [fid, off],
          },
        ),
      ],
      tagx: const [(1, 1), (6, 2)],
      labels: const ['Table of Contents'],
      encoding: encoding,
    );
  }
  return Kf8Content._(
    text: all.toBytes(),
    fdst: fdst.buffer.asUint8List(),
    flowCount: ranges.length,
    skeleton: buildKf8SkeletonIndex(skeletons),
    fragments: buildKf8FragmentIndex(fragments),
    ncx: ncxRecords,
    guide: guideRecords,
    positions: Map.unmodifiable(marks),
  );
}
