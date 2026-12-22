/// TXT decoding (add-companion-texts design D6, spec "Text encoding detection
/// for TXT").
///
/// Detection order, exactly as the design gives it:
///
/// 1. a byte-order mark: UTF-8, UTF-16 little endian, UTF-16 big endian (a
///    UTF-32 mark is refused: the design lists no UTF-32);
/// 2. strict UTF-8: overlong forms, surrogates, code points above U+10FFFF
///    and truncated sequences make the whole file fail this step; nothing is
///    repaired silently;
/// 3. before step 2, UTF-16 without a mark when the first 16 KiB hold NUL
///    bytes in the pattern of Latin UTF-16 ([bareUtf16Endian]);
/// 4. a small legacy detector over Windows-1252, ISO-8859-15 (ISO-8859-1 is
///    read through Windows-1252, which is identical outside 0x80 to 0x9F, a
///    range ISO-8859-1 text does not use), Windows-1250 and Windows-1251, by
///    byte statistics (see [_detectLegacy]). Bytes a code page leaves
///    undefined decode to U+FFFD.
///
/// Before any of that the shared binary guard of the sniffer
/// ([sniffTextBytes], on a 16 KiB prefix) refuses data with NUL bytes or many
/// control characters. After decoding, a text with more than
/// [CompanionTextLimits.maxReplacementPercent] percent U+FFFD, counted over
/// the decoded characters (a surrogate pair is one character), or with more
/// than 2 percent control characters is refused as
/// [TextRefusal.notReadableText]. Doubtful input is refused, not shown.
///
/// The decoder is read-only: it never writes to its input and returns a new
/// string; the stored file stays as imported. Line endings are not
/// normalised here (design D6 gives that to the paragraph splitter of the TXT
/// converter). Work is linear in the input; nothing throws on any bytes.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../../library/import/import_file_system.dart';
import 'limits.dart';
import 'sniff.dart';

/// The encoding a text was decoded from.
enum TextEncoding {
  /// UTF-8 without a byte-order mark.
  utf8,

  /// UTF-8 with a byte-order mark (stripped).
  utf8Bom,

  /// UTF-16 little endian, with or without a byte-order mark.
  utf16le,

  /// UTF-16 big endian, with or without a byte-order mark.
  utf16be,

  /// Windows-1252 (Western European), also standing for ISO-8859-1.
  windows1252,

  /// ISO-8859-15 (Latin-9).
  iso8859_15,

  /// Windows-1250 (Central European).
  windows1250,

  /// Windows-1251 (Cyrillic).
  windows1251,
}

/// The outcome of [decodeText].
sealed class TextDecodeResult {
  const TextDecodeResult();
}

/// The bytes were decoded.
final class TextDecoded extends TextDecodeResult {
  const TextDecoded({
    required this.text,
    required this.encoding,
    required this.bomStripped,
    required this.replacementCount,
  });

  /// The decoded text, without a byte-order mark; line endings as stored.
  final String text;

  /// The detected encoding.
  final TextEncoding encoding;

  /// Whether a byte-order mark was removed from the start.
  final bool bomStripped;

  /// How many U+FFFD the text holds (at most 1 percent of its characters).
  final int replacementCount;

  @override
  String toString() => 'TextDecoded(${encoding.name}, ${text.length} units)';
}

/// The bytes are not readable text.
final class TextDecodeRefused extends TextDecodeResult {
  const TextDecodeRefused(this.reason);

  final TextRefusal reason;

  /// The user-facing message.
  String get message => reason.message;

  /// The localisation key of [message].
  String get messageKey => reason.messageKey;

  @override
  String toString() => 'TextDecodeRefused(${reason.name})';
}

/// Decodes [bytes] as text. [bytes] is only read, never modified.
TextDecodeResult decodeText(Uint8List bytes) {
  try {
    return _decode(bytes);
  } on Object {
    return const TextDecodeRefused(TextRefusal.notReadableText);
  }
}

/// Reads the file at [path] (at most [CompanionTextLimits.maxFileBytes]) and
/// decodes it with [decodeText]; the file is only read.
Future<TextDecodeResult> decodeTextFile(
  ImportFileSystem fileSystem,
  String path,
) async {
  ChunkReader? reader;
  try {
    final info = await fileSystem.stat(path);
    if (info == null || !info.isFile) {
      return const TextDecodeRefused(TextRefusal.unreadable);
    }
    final size = info.sizeBytes;
    if (size > CompanionTextLimits.maxFileBytes) {
      return const TextDecodeRefused(TextRefusal.tooLarge);
    }
    if (size <= 0) return const TextDecodeRefused(TextRefusal.empty);
    reader = await fileSystem.openRead(path);
    final bytes = Uint8List(size);
    var filled = 0;
    while (filled < size) {
      final chunk = Uint8List(
        size - filled < _readChunk ? size - filled : _readChunk,
      );
      final n = await reader.readInto(chunk, chunk.length);
      if (n <= 0) break;
      bytes.setRange(filled, filled + n, chunk);
      filled += n;
    }
    if (filled != size) return const TextDecodeRefused(TextRefusal.unreadable);
    return decodeText(bytes);
  } on ImportIoException {
    return const TextDecodeRefused(TextRefusal.unreadable);
  } on Object {
    return const TextDecodeRefused(TextRefusal.corrupt);
  } finally {
    try {
      await reader?.close();
    } on Object {
      // Closing a file that failed to open or read is best effort.
    }
  }
}

const _readChunk = 1024 * 1024;
const _replacement = 0xFFFD;
const _notText = TextDecodeRefused(TextRefusal.notReadableText);

TextDecodeResult _decode(Uint8List b) {
  if (b.isEmpty) return const TextDecodeRefused(TextRefusal.empty);
  if (b.length > CompanionTextLimits.maxFileBytes) {
    return const TextDecodeRefused(TextRefusal.tooLarge);
  }
  // UTF-32 marks (not in the design's list): refuse rather than guess.
  if (b.length >= 4 &&
      ((b[0] == 0xFF && b[1] == 0xFE && b[2] == 0 && b[3] == 0) ||
          (b[0] == 0 && b[1] == 0 && b[2] == 0xFE && b[3] == 0xFF))) {
    return _notText;
  }
  final prefixLength = b.length < sniffPrefixBytes
      ? b.length
      : sniffPrefixBytes;
  if (sniffTextBytes(Uint8List.sublistView(b, 0, prefixLength))
      is TextSniffRefused) {
    return _notText;
  }

  String text;
  TextEncoding encoding;
  var bom = false;
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
    bom = true;
    final body = Uint8List.sublistView(b, 3);
    final s = _strictUtf8(body);
    if (s == null) return _notText;
    text = s;
    encoding = TextEncoding.utf8Bom;
  } else if (b.length >= 2 && b[0] == 0xFF && b[1] == 0xFE) {
    bom = true;
    text = _utf16(b, 2, little: true);
    encoding = TextEncoding.utf16le;
  } else if (b.length >= 2 && b[0] == 0xFE && b[1] == 0xFF) {
    bom = true;
    text = _utf16(b, 2, little: false);
    encoding = TextEncoding.utf16be;
  } else if (_hasNul(b, prefixLength)) {
    // The guard let NUL bytes through only for UTF-16 without a mark.
    final little = bareUtf16Endian(Uint8List.sublistView(b, 0, prefixLength));
    if (little == null) return _notText;
    text = _utf16(b, 0, little: little);
    encoding = little ? TextEncoding.utf16le : TextEncoding.utf16be;
  } else {
    final s = _strictUtf8(b);
    if (s != null) {
      text = s;
      encoding = TextEncoding.utf8;
    } else {
      encoding = _detectLegacy(b);
      text = _legacy(b, encoding);
    }
  }
  if (text.isEmpty) return const TextDecodeRefused(TextRefusal.empty);

  var replacements = 0;
  var control = 0;
  var characters = text.length;
  for (var i = 0; i < text.length; i++) {
    final u = text.codeUnitAt(i);
    if (u == _replacement) {
      replacements++;
    } else if (u < 0x20) {
      if (u != 0x09 && u != 0x0A && u != 0x0C && u != 0x0D) control++;
    } else if (u == 0x7F) {
      control++;
    } else if (u >= 0xDC00 && u <= 0xDFFF) {
      characters--; // low half of a surrogate pair: one character in all
    }
  }
  if (replacements * 100 >
          characters * CompanionTextLimits.maxReplacementPercent ||
      control * 50 > characters) {
    return _notText;
  }
  return TextDecoded(
    text: text,
    encoding: encoding,
    bomStripped: bom,
    replacementCount: replacements,
  );
}

/// The text of [b] if it is well-formed UTF-8, else null. The Dart decoder
/// rejects overlongs, surrogates, values above U+10FFFF and truncation.
String? _strictUtf8(Uint8List b) {
  try {
    return const Utf8Decoder().convert(b);
  } on FormatException {
    return null;
  }
}

bool _hasNul(Uint8List b, int length) {
  for (var i = 0; i < length; i++) {
    if (b[i] == 0) return true;
  }
  return false;
}

/// UTF-16 from [start]; unpaired surrogates and a trailing odd byte become
/// U+FFFD.
String _utf16(Uint8List b, int start, {required bool little}) {
  final count = (b.length - start + 1) ~/ 2;
  final units = Uint16List(count);
  var n = 0;
  var i = start;
  while (i < b.length) {
    int u;
    if (i + 1 >= b.length) {
      u = _replacement;
      i += 1;
    } else {
      u = little ? b[i] | (b[i + 1] << 8) : (b[i] << 8) | b[i + 1];
      i += 2;
    }
    if (u >= 0xD800 && u <= 0xDBFF) {
      if (i + 1 < b.length) {
        final v = little ? b[i] | (b[i + 1] << 8) : (b[i] << 8) | b[i + 1];
        if (v >= 0xDC00 && v <= 0xDFFF) {
          units[n++] = u;
          units[n++] = v;
          i += 2;
          continue;
        }
      }
      u = _replacement;
    } else if (u >= 0xDC00 && u <= 0xDFFF) {
      u = _replacement;
    }
    units[n++] = u;
  }
  return String.fromCharCodes(Uint16List.sublistView(units, 0, n));
}

/// Decodes [bytes] as Windows-1252 (the MOBI reader's legacy encoding).
/// Never throws; the five unassigned bytes map to their C1 code points.
String decodeWindows1252(Uint8List bytes) =>
    _legacy(bytes, TextEncoding.windows1252);

String _legacy(Uint8List b, TextEncoding encoding) {
  final table = _table(encoding);
  final units = Uint16List(b.length);
  for (var i = 0; i < b.length; i++) {
    units[i] = table[b[i]];
  }
  return String.fromCharCodes(units);
}

// Bytes whose Windows-1250 letter is distinctive against Windows-1252
// (S caron, S acute, T caron, Z caron, Z acute and the Polish and Slovak
// letters): Windows-1250 evidence.
final _marks1250 = _byteSet(const [
  0x8A, 0x8C, 0x8D, 0x8E, 0x8F, 0x9A, 0x9C, 0x9D, 0x9E, 0x9F, 0xA5, 0xB3, //
  0xB9,
]);

Uint8List _byteSet(List<int> bytes) {
  final set = Uint8List(256);
  for (final v in bytes) {
    set[v] = 1;
  }
  return set;
}

/// Chooses the legacy encoding of [b] by byte statistics:
///
/// * Windows-1251 when high bytes dominate the letters (more than half of
///   ASCII letters plus bytes 0xC0 to 0xFF, and at least 3): Cyrillic text is
///   dense in high bytes, Western text is not;
/// * Windows-1250 when at least 2 high bytes are 1250-distinctive and they
///   are at least a third of all high bytes (Polish, Czech, Hungarian text);
/// * ISO-8859-15 when 0xA4 (the euro sign there, a currency sign in
///   ISO-8859-1) occurs and no byte lies in 0x80 to 0x9F, which only
///   Windows code pages use for text;
/// * otherwise Windows-1252.
TextEncoding _detectLegacy(Uint8List b) {
  var high = 0;
  var highLetters = 0;
  var asciiLetters = 0;
  var marks = 0;
  var c1 = 0;
  var a4 = 0;
  for (final v in b) {
    if (v < 0x80) {
      if ((v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)) asciiLetters++;
      continue;
    }
    high++;
    if (v >= 0xC0) highLetters++;
    if (_marks1250[v] == 1) marks++;
    if (v <= 0x9F) c1++;
    if (v == 0xA4) a4++;
  }
  if (highLetters >= 3 && highLetters * 2 > asciiLetters + highLetters) {
    return TextEncoding.windows1251;
  }
  if (marks >= 2 && marks * 3 >= high) return TextEncoding.windows1250;
  if (a4 > 0 && c1 == 0) return TextEncoding.iso8859_15;
  return TextEncoding.windows1252;
}

final _tables = <TextEncoding, Uint16List>{};

Uint16List _table(TextEncoding encoding) =>
    _tables[encoding] ??= _buildTable(encoding);

Uint16List _buildTable(TextEncoding encoding) {
  final t = Uint16List(256);
  for (var i = 0; i < 0x80; i++) {
    t[i] = i;
  }
  switch (encoding) {
    case TextEncoding.windows1252:
      _fill(t, 0x80, _w1252c1);
      _identity(t, 0xA0);
    case TextEncoding.iso8859_15:
      _identity(t, 0x80);
      const swaps = {
        0xA4: 0x20AC,
        0xA6: 0x0160,
        0xA8: 0x0161,
        0xB4: 0x017D,
        0xB8: 0x017E,
        0xBC: 0x0152,
        0xBD: 0x0153,
        0xBE: 0x0178,
      };
      swaps.forEach((k, v) => t[k] = v);
    case TextEncoding.windows1250:
      _fill(t, 0x80, _w1250);
    case TextEncoding.windows1251:
      _fill(t, 0x80, _w1251Upper);
      for (var i = 0xC0; i < 0x100; i++) {
        t[i] = 0x0410 + (i - 0xC0);
      }
    case TextEncoding.utf8:
    case TextEncoding.utf8Bom:
    case TextEncoding.utf16le:
    case TextEncoding.utf16be:
      _identity(t, 0x80);
  }
  return t;
}

void _identity(Uint16List t, int from) {
  for (var i = from; i < 0x100; i++) {
    t[i] = i;
  }
}

void _fill(Uint16List t, int at, List<int> values) {
  for (var i = 0; i < values.length; i++) {
    t[at + i] = values[i];
  }
}

const _w1252c1 = <int>[
  0x20AC, 0xFFFD, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0xFFFD, 0x017D, 0xFFFD,
  0xFFFD, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
  0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0xFFFD, 0x017E, 0x0178,
];

/// Windows-1251, 0x80 to 0xBF.
const _w1251Upper = <int>[
  0x0402, 0x0403, 0x201A, 0x0453, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x20AC, 0x2030, 0x0409, 0x2039, 0x040A, 0x040C, 0x040B, 0x040F,
  0x0452, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
  0xFFFD, 0x2122, 0x0459, 0x203A, 0x045A, 0x045C, 0x045B, 0x045F,
  0x00A0, 0x040E, 0x045E, 0x0408, 0x00A4, 0x0490, 0x00A6, 0x00A7,
  0x0401, 0x00A9, 0x0404, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x0407,
  0x00B0, 0x00B1, 0x0406, 0x0456, 0x0491, 0x00B5, 0x00B6, 0x00B7,
  0x0451, 0x2116, 0x0454, 0x00BB, 0x0458, 0x0405, 0x0455, 0x0457,
];

/// Windows-1250, 0x80 to 0xFF.
const _w1250 = <int>[
  0x20AC, 0xFFFD, 0x201A, 0xFFFD, 0x201E, 0x2026, 0x2020, 0x2021, //
  0xFFFD, 0x2030, 0x0160, 0x2039, 0x015A, 0x0164, 0x017D, 0x0179,
  0xFFFD, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
  0xFFFD, 0x2122, 0x0161, 0x203A, 0x015B, 0x0165, 0x017E, 0x017A,
  0x00A0, 0x02C7, 0x02D8, 0x0141, 0x00A4, 0x0104, 0x00A6, 0x00A7,
  0x00A8, 0x00A9, 0x015E, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x017B,
  0x00B0, 0x00B1, 0x02DB, 0x0142, 0x00B4, 0x00B5, 0x00B6, 0x00B7,
  0x00B8, 0x0105, 0x015F, 0x00BB, 0x013D, 0x02DD, 0x013E, 0x017C,
  0x0154, 0x00C1, 0x00C2, 0x0102, 0x00C4, 0x0139, 0x0106, 0x00C7,
  0x010C, 0x00C9, 0x0118, 0x00CB, 0x011A, 0x00CD, 0x00CE, 0x010E,
  0x0110, 0x0143, 0x0147, 0x00D3, 0x00D4, 0x0150, 0x00D6, 0x00D7,
  0x0158, 0x016E, 0x00DA, 0x0170, 0x00DC, 0x00DD, 0x0162, 0x00DF,
  0x0155, 0x00E1, 0x00E2, 0x0103, 0x00E4, 0x013A, 0x0107, 0x00E7,
  0x010D, 0x00E9, 0x0119, 0x00EB, 0x011B, 0x00ED, 0x00EE, 0x010F,
  0x0111, 0x0144, 0x0148, 0x00F3, 0x00F4, 0x0151, 0x00F6, 0x00F7,
  0x0159, 0x016F, 0x00FA, 0x0171, 0x00FC, 0x00FD, 0x0163, 0x02D9,
];
