/// The record 0 headers of a MOBI part (add-companion-texts task 2.7): the
/// PalmDOC header, the MOBI header (read by its declared length, so longer
/// headers of newer writers are fine and fields past a shorter header are
/// simply absent) and the EXTH metadata block.
///
/// Field offsets are from the start of record 0 (the PalmDOC header is its
/// first 16 bytes), as in the MobileRead wiki and calibre's reader.
library;

import 'dart:convert' show Utf8Decoder;
import 'dart:typed_data';

import '../ingest/decode_text.dart' show decodeWindows1252;
import '../ingest/limits.dart';
import 'mobi_result.dart';
import 'palm_database.dart' show palmDocHeaderBytes;

/// The compression of a part's text records.
enum MobiCompression {
  none(1),
  palmDoc(2),
  huffCdic(17480);

  const MobiCompression(this.code);

  /// The PalmDOC header value.
  final int code;

  /// The compression of [code], or null when it is not supported.
  static MobiCompression? of(int code) {
    for (final c in values) {
      if (c.code == code) return c;
    }
    return null;
  }
}

/// The text encoding of a part's text and metadata.
enum MobiTextEncoding {
  windows1252(1252),
  utf8(65001);

  const MobiTextEncoding(this.codePage);

  /// The MOBI header value.
  final int codePage;

  /// The encoding of [codePage], or null when it is not supported.
  static MobiTextEncoding? of(int codePage) {
    for (final e in values) {
      if (e.codePage == codePage) return e;
    }
    return null;
  }

  /// Decodes [bytes]; malformed UTF-8 becomes U+FFFD. Never throws.
  String decode(Uint8List bytes) => switch (this) {
    MobiTextEncoding.windows1252 => decodeWindows1252(bytes),
    MobiTextEncoding.utf8 => const Utf8Decoder(
      allowMalformed: true,
    ).convert(bytes),
  };
}

/// EXTH record types the reader names (MobileRead wiki "MOBI", EXTH).
abstract final class MobiExthType {
  static const author = 100;
  static const publisher = 101;
  static const description = 103;
  static const isbn = 104;
  static const subject = 105;
  static const publishedDate = 106;
  static const rights = 109;
  static const kf8Boundary = 121;
  static const coverOffset = 201;
  static const thumbnailOffset = 202;
  static const updatedTitle = 503;
  static const language = 524;
}

/// One EXTH record as stored.
final class MobiExthRecord {
  const MobiExthRecord(this.type, this.data);

  final int type;
  final Uint8List data;

  /// [data] as a big-endian unsigned integer when it is 1 to 4 bytes long.
  int? get number {
    if (data.isEmpty || data.length > 4) return null;
    var v = 0;
    for (final b in data) {
      v = (v << 8) | b;
    }
    return v;
  }
}

/// The book's metadata from the full name and the EXTH block.
final class MobiMetadata {
  const MobiMetadata({
    this.title,
    this.authors = const [],
    this.publisher,
    this.description,
    this.language,
    this.isbn,
    this.subjects = const [],
    this.publishedDate,
    this.rights,
    this.coverImage,
    this.thumbnailImage,
    this.kf8Boundary,
    this.exth = const [],
  });

  /// EXTH 503, else the MOBI full name, else the PalmDB name.
  final String? title;

  /// EXTH 100, in order.
  final List<String> authors;
  final String? publisher;
  final String? description;

  /// EXTH 524, else a language derived from the MOBI header locale.
  final String? language;
  final String? isbn;
  final List<String> subjects;
  final String? publishedDate;
  final String? rights;

  /// EXTH 201: the cover as an image number (0-based from the first image
  /// record).
  final int? coverImage;

  /// EXTH 202: the thumbnail as an image number.
  final int? thumbnailImage;

  /// EXTH 121: the record index of the KF8 record 0 in a combined MOBI 6
  /// and KF8 file.
  final int? kf8Boundary;

  /// Every EXTH record read (at most [CompanionTextLimits.maxMobiExthRecords]).
  final List<MobiExthRecord> exth;
}

/// The parsed record 0 of one part (MOBI 6, KF8, or a bare PalmDOC book).
/// Record indexes are as stored: relative to the part's record 0.
final class MobiHeader {
  const MobiHeader({
    required this.compressionCode,
    required this.textLength,
    required this.textRecordCount,
    required this.recordSize,
    required this.encryption,
    required this.encoding,
    required this.metadata,
    this.mobiHeaderLength,
    this.mobiType,
    this.version,
    this.firstNonBookIndex,
    this.locale,
    this.firstImageIndex,
    this.huffRecordIndex,
    this.huffRecordCount = 0,
    this.extraDataFlags = 0,
    this.firstContentIndex,
    this.lastContentIndex,
    this.fcisIndex,
    this.flisIndex,
    this.ncxIndex,
    this.fdstIndex,
    this.fdstCount,
    this.fragmentIndex,
    this.skeletonIndex,
    this.guideIndex,
  });

  /// PalmDOC header: compression value (see [compression]).
  final int compressionCode;

  /// The supported compression, or null.
  MobiCompression? get compression => MobiCompression.of(compressionCode);

  /// Uncompressed text length declared by the PalmDOC header.
  final int textLength;

  /// Text records, which are records 1 to [textRecordCount].
  final int textRecordCount;

  /// Uncompressed size of a text record (4096 in practice).
  final int recordSize;

  /// PalmDOC encryption type; 0 means none.
  final int encryption;

  /// Text encoding: from the MOBI header, Windows-1252 without one.
  final MobiTextEncoding encoding;

  final MobiMetadata metadata;

  /// The MOBI header's declared length, or null for a bare PalmDOC book.
  final int? mobiHeaderLength;

  bool get hasMobiHeader => mobiHeaderLength != null;

  /// MOBI type (2 a book, 3 a PalmDOC book, ...).
  final int? mobiType;

  /// MOBI file version (6 for MOBI 6, 8 for KF8).
  final int? version;

  bool get isKf8 => (version ?? 0) >= 8;

  final int? firstNonBookIndex;

  /// MOBI header locale (language id in the low byte).
  final int? locale;

  final int? firstImageIndex;

  /// Record index of the HUFF record (HUFF/CDIC compression).
  final int? huffRecordIndex;

  /// HUFF plus CDIC records.
  final int huffRecordCount;

  /// Which trailing entries text records carry (bit 0: multibyte overlap;
  /// bits 1 to 15: size-prefixed entries).
  final int extraDataFlags;

  /// MOBI 6 only (KF8 stores the FDST there instead).
  final int? firstContentIndex;
  final int? lastContentIndex;
  final int? fcisIndex;
  final int? flisIndex;

  /// Record index of the INDX of the table of contents.
  final int? ncxIndex;

  /// KF8 only.
  final int? fdstIndex;
  final int? fdstCount;
  final int? fragmentIndex;
  final int? skeletonIndex;
  final int? guideIndex;

  /// Parses [record0] of a part. [palmName] is the PalmDB name, the last
  /// title fallback. [requireMobiHeader] is false only for a `TEXtREAd`
  /// book. Throws [MobiError] for a header that is cut off or that names an
  /// unsupported encoding; compression and encryption are checked by the
  /// caller.
  static MobiHeader parse(
    Uint8List record0, {
    required String palmName,
    required bool requireMobiHeader,
  }) {
    mobiCheck(
      record0.length >= palmDocHeaderBytes,
      MobiProblem.truncated,
      'record 0 is ${record0.length} bytes',
    );
    final d = ByteData.sublistView(record0);
    final compression = d.getUint16(0);
    final textLength = d.getUint32(4);
    final textRecords = d.getUint16(8);
    final recordSize = d.getUint16(10);
    final encryption = d.getUint16(12);
    final hasMobi =
        record0.length >= 24 && String.fromCharCodes(record0, 16, 20) == 'MOBI';
    if (!hasMobi) {
      mobiCheck(!requireMobiHeader, MobiProblem.notMobi, 'no MOBI header');
      return MobiHeader(
        compressionCode: compression,
        textLength: textLength,
        textRecordCount: textRecords,
        recordSize: recordSize,
        encryption: encryption,
        encoding: MobiTextEncoding.windows1252,
        metadata: MobiMetadata(title: palmName.isEmpty ? null : palmName),
      );
    }
    final headerLength = d.getUint32(20);
    // The MOBI header begins at 16; its fields end at 16 + its length, and
    // never past record 0.
    final end = headerLength > record0.length - 16
        ? record0.length
        : 16 + headerLength;
    mobiCheck(end >= 32, MobiProblem.truncated, 'MOBI header too short');
    int? u32(int at) => at + 4 <= end ? d.getUint32(at) : null;
    int? index(int at) {
      final v = u32(at);
      return v == null || v == 0xFFFFFFFF ? null : v;
    }

    final codePage = d.getUint32(28);
    final encoding = MobiTextEncoding.of(codePage);
    if (encoding == null) {
      throw MobiError(
        MobiProblem.unsupportedEncoding,
        'text encoding $codePage',
      );
    }
    final version = u32(36);
    final kf8 = (version ?? 0) >= 8;
    int? u16(int at) => at + 2 <= end ? d.getUint16(at) : null;
    final exthFlags = u32(128) ?? 0;
    final locale = u32(92);
    // Calibre reads the flags only when the header is at least 0xE4 long.
    final extraFlags = headerLength >= 0xE4 ? (u16(0xF2) ?? 0) : 0;

    String? fullName;
    final nameOffset = u32(84);
    final nameLength = u32(88);
    if (nameOffset != null &&
        nameLength != null &&
        nameLength > 0 &&
        nameOffset <= record0.length &&
        nameLength <= record0.length - nameOffset) {
      fullName = _text(
        Uint8List.sublistView(record0, nameOffset, nameOffset + nameLength),
        encoding,
      );
    }

    final exth = (exthFlags & 0x40) != 0
        ? _readExth(record0, 16 + headerLength)
        : const <MobiExthRecord>[];
    final metadata = _metadata(
      exth,
      encoding,
      fullName: fullName,
      palmName: palmName,
      locale: locale,
    );

    int? firstContent;
    int? lastContent;
    if (!kf8) {
      final first = u16(192);
      final last = u16(194);
      firstContent = first == null || first == 0xFFFF ? null : first;
      lastContent = last == null || last == 0xFFFF ? null : last;
    }
    return MobiHeader(
      compressionCode: compression,
      textLength: textLength,
      textRecordCount: textRecords,
      recordSize: recordSize,
      encryption: encryption,
      encoding: encoding,
      metadata: metadata,
      mobiHeaderLength: headerLength,
      mobiType: u32(24),
      version: version,
      firstNonBookIndex: index(80),
      locale: locale,
      firstImageIndex: index(108),
      huffRecordIndex: index(112),
      huffRecordCount: u32(116) ?? 0,
      extraDataFlags: extraFlags,
      firstContentIndex: firstContent,
      lastContentIndex: lastContent,
      fcisIndex: kf8 ? null : index(200),
      flisIndex: kf8 ? null : index(208),
      ncxIndex: index(0xF4),
      fdstIndex: kf8 ? index(0xC0) : null,
      fdstCount: kf8 ? u32(0xC4) : null,
      fragmentIndex: kf8 ? index(0xF8) : null,
      skeletonIndex: kf8 ? index(0xFC) : null,
      guideIndex: kf8 ? index(0x104) : null,
    );
  }
}

String? _text(Uint8List bytes, MobiTextEncoding encoding) {
  final cut = bytes.length > CompanionTextLimits.maxMobiMetadataBytes
      ? Uint8List.sublistView(
          bytes,
          0,
          CompanionTextLimits.maxMobiMetadataBytes,
        )
      : bytes;
  final s = encoding.decode(cut).replaceAll('\u0000', '').trim();
  return s.isEmpty ? null : s;
}

/// Reads the EXTH block at [at] in [record0]. A missing or malformed block
/// yields the records read before the damage: metadata is not essential to
/// read the text.
List<MobiExthRecord> _readExth(Uint8List record0, int at) {
  if (at < 0 || at > record0.length - 12) return const [];
  if (String.fromCharCodes(record0, at, at + 4) != 'EXTH') return const [];
  final d = ByteData.sublistView(record0);
  final declared = d.getUint32(at + 4);
  final blockEnd = declared >= 12 && declared <= record0.length - at
      ? at + declared
      : record0.length;
  final count = d.getUint32(at + 8);
  final out = <MobiExthRecord>[];
  var p = at + 12;
  for (
    var i = 0;
    i < count && out.length < CompanionTextLimits.maxMobiExthRecords;
    i++
  ) {
    if (p > blockEnd - 8) break;
    final type = d.getUint32(p);
    final length = d.getUint32(p + 4);
    if (length < 8 || length > blockEnd - p) break;
    out.add(
      MobiExthRecord(type, Uint8List.sublistView(record0, p + 8, p + length)),
    );
    p += length;
  }
  return List.unmodifiable(out);
}

MobiMetadata _metadata(
  List<MobiExthRecord> exth,
  MobiTextEncoding encoding, {
  required String? fullName,
  required String palmName,
  required int? locale,
}) {
  String? first(int type) {
    for (final r in exth) {
      if (r.type == type) {
        final s = _text(r.data, encoding);
        if (s != null) return s;
      }
    }
    return null;
  }

  List<String> all(int type) => [
    for (final r in exth)
      if (r.type == type) ?_text(r.data, encoding),
  ];

  int? number(int type) {
    for (final r in exth) {
      if (r.type == type) return r.number;
    }
    return null;
  }

  int? imageNumber(int type) {
    final n = number(type);
    return n == null || n == 0xFFFFFFFF ? null : n;
  }

  final kf8 = number(MobiExthType.kf8Boundary);
  return MobiMetadata(
    title:
        first(MobiExthType.updatedTitle) ??
        fullName ??
        (palmName.trim().isEmpty ? null : palmName.trim()),
    authors: List.unmodifiable(all(MobiExthType.author)),
    publisher: first(MobiExthType.publisher),
    description: first(MobiExthType.description),
    language: first(MobiExthType.language) ?? _localeLanguage(locale),
    isbn: first(MobiExthType.isbn),
    subjects: List.unmodifiable(all(MobiExthType.subject)),
    publishedDate: first(MobiExthType.publishedDate),
    rights: first(MobiExthType.rights),
    coverImage: imageNumber(MobiExthType.coverOffset),
    thumbnailImage: imageNumber(MobiExthType.thumbnailOffset),
    kf8Boundary: kf8 == null || kf8 == 0xFFFFFFFF ? null : kf8,
    exth: exth,
  );
}

/// The primary language ids (Windows LANGID low byte) of common book
/// languages; others give no language.
const _languages = {
  0x01: 'ar',
  0x04: 'zh',
  0x05: 'cs',
  0x06: 'da',
  0x07: 'de',
  0x08: 'el',
  0x09: 'en',
  0x0A: 'es',
  0x0B: 'fi',
  0x0C: 'fr',
  0x0D: 'he',
  0x0E: 'hu',
  0x10: 'it',
  0x11: 'ja',
  0x12: 'ko',
  0x13: 'nl',
  0x14: 'no',
  0x15: 'pl',
  0x16: 'pt',
  0x19: 'ru',
  0x1D: 'sv',
  0x1F: 'tr',
  0x39: 'hi',
  0x45: 'bn',
};

String? _localeLanguage(int? locale) =>
    locale == null ? null : _languages[locale & 0xFF];
