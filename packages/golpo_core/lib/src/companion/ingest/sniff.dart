/// Content-based format sniffing of a companion text file (add-companion-texts
/// design D3, spec "Validation of every text file").
///
/// The format is decided by the bytes, never by the file name or a declared
/// MIME type. Work is bounded: the size is checked first, then a prefix of
/// [sniffPrefixBytes] is read and, for a zip, the end record and central
/// directory (read by the shared zip reader within its own limits). Nothing
/// here throws on any byte sequence.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../../library/import/import_file_system.dart';
import '../../../library/import/zip_archive.dart';
import '../../plugins/contracts/text_item.dart' show TextFormat;
import 'limits.dart';

/// Bytes read from the start of a file to recognise it. Not a design number:
/// big enough for the PalmDB header and for a meaningful binary check of
/// text, small enough to be free.
const sniffPrefixBytes = 16 * 1024;

/// The media type the `mimetype` entry of an EPUB must hold.
const _epubMimetype = 'application/epub+zip';

/// Why a file was refused. [messageKey] is the stable key for localisation;
/// [message] is the English wording of the spec.
enum TextRefusal {
  /// Over the size limit (100 MiB, shown as 104.9 MB); decided from the size alone.
  tooLarge(
    'companionText.fileTooLarge',
    'This file is too large to link (limit 104.9 MB)',
  ),

  /// No bytes.
  empty('companionText.unreadableBook', 'This book could not be read'),

  /// A recognisable container that is damaged or cut off (a zip with no
  /// readable directory, a PalmDB header that stops early).
  corrupt('companionText.unreadableBook', 'This book could not be read'),

  /// An archive over the entry, size or compression-ratio limits (a zip
  /// bomb): "This file looks unsafe" (spec scenario "Zip bomb").
  archiveLimits('companionText.unsafeFile', 'This file looks unsafe'),

  /// An archive with a hostile entry: a path escaping the book, a link or
  /// special file, a nested archive, colliding names or overlapping entries
  /// (spec scenario "Path traversal entry").
  unsafe('companionText.unsafeFile', 'This file looks unsafe'),

  /// The file could not be opened or read.
  unreadable('companionText.unreadableBook', 'This book could not be read'),

  /// Text that cannot be decoded as readable text (binary data, or more than
  /// 1 percent replacement characters).
  notReadableText(
    'companionText.notReadableText',
    'This file does not look like readable text',
  ),

  /// A book protected by DRM: an EPUB whose `encryption.xml` declares
  /// anything but font obfuscation, or a MOBI whose header marks encryption
  /// (spec "DRM-protected files are rejected"). Golpo never removes DRM.
  drmProtected(
    'companionText.drmProtected',
    'This book is protected by DRM and cannot be used in Golpo',
  ),

  /// A MOBI the reader cannot decode: a compression scheme other than none,
  /// PalmDOC or HUFF/CDIC, or a text encoding other than Windows-1252 or
  /// UTF-8 (spec scenario "Undecodable MOBI").
  mobiUnsupported(
    'companionText.mobiUnsupported',
    'This MOBI file uses an unsupported format',
  ),

  /// No supported format recognised.
  unknown(
    'companionText.unsupportedFormat',
    'Golpo can link EPUB, MOBI and TXT files',
  );

  const TextRefusal(this.messageKey, this.message);

  /// Stable localisation key of the user-facing message.
  final String messageKey;

  /// The English message shown to the user.
  final String message;
}

/// The outcome of [sniffTextFormat].
sealed class TextSniffResult {
  const TextSniffResult();
}

/// The file is [format].
final class TextSniffed extends TextSniffResult {
  const TextSniffed(this.format);

  /// The detected format (not the declared one).
  final TextFormat format;

  @override
  String toString() => 'TextSniffed(${format.name})';
}

/// The file is refused for [reason].
final class TextSniffRefused extends TextSniffResult {
  const TextSniffRefused(this.reason);

  final TextRefusal reason;

  /// The user-facing message.
  String get message => reason.message;

  /// The localisation key of [message].
  String get messageKey => reason.messageKey;

  @override
  String toString() => 'TextSniffRefused(${reason.name})';
}

/// Decides the format of the file at [path] by its content.
///
/// Rules:
/// * size 0 is [TextRefusal.empty]; a size over
///   [CompanionTextLimits.maxFileBytes] is [TextRefusal.tooLarge] before any
///   byte is read;
/// * EPUB: the file starts with a zip signature and its central directory
///   has a `mimetype` entry holding `application/epub+zip`. Entry order is
///   not enforced; a stored `mimetype` is read, a deflated one of the exact
///   20-byte size is accepted when `META-INF/container.xml` exists too (no
///   inflater is used here). Any other zip is [TextRefusal.unknown]; a zip
///   whose directory cannot be read is [TextRefusal.corrupt]; one over the
///   archive limits is [TextRefusal.archiveLimits];
/// * MOBI: `BOOKMOBI` (or the PalmDOC `TEXtREAd`) at offset 60 of a PalmDB
///   header; a header cut before its 78 bytes is [TextRefusal.corrupt]. DRM
///   is not examined here;
/// * TXT: a UTF-8 or UTF-16 byte-order mark, UTF-16 without a mark (zero
///   bytes at one byte parity, Latin text), or UTF-8 or legacy 8-bit text;
///   in every case no NUL byte (outside UTF-16) and at most 2 percent
///   control characters in the prefix. A web page is no text: a site's error
///   page in place of a book is [TextRefusal.unknown].
Future<TextSniffResult> sniffTextFormat(
  ImportFileSystem fileSystem,
  String path,
) async {
  ChunkReader? reader;
  try {
    final info = await fileSystem.stat(path);
    if (info == null || !info.isFile) {
      return const TextSniffRefused(TextRefusal.unreadable);
    }
    final size = info.sizeBytes;
    if (size > CompanionTextLimits.maxFileBytes) {
      return const TextSniffRefused(TextRefusal.tooLarge);
    }
    if (size <= 0) return const TextSniffRefused(TextRefusal.empty);
    reader = await fileSystem.openRead(path);
    final prefix = await _readPrefix(reader, size);
    if (prefix.isEmpty) return const TextSniffRefused(TextRefusal.unreadable);
    if (_isZip(prefix)) return await _sniffZip(reader, size);
    final mobi = _sniffMobi(prefix, size);
    if (mobi != null) return mobi;
    return sniffTextBytes(prefix);
  } on ImportIoException {
    return const TextSniffRefused(TextRefusal.unreadable);
  } on Object {
    return const TextSniffRefused(TextRefusal.corrupt);
  } finally {
    try {
      await reader?.close();
    } on Object {
      // Closing a file that failed to open or read is best effort.
    }
  }
}

Future<Uint8List> _readPrefix(ChunkReader reader, int size) async {
  final want = size < sniffPrefixBytes ? size : sniffPrefixBytes;
  final buffer = Uint8List(want);
  var filled = 0;
  while (filled < want) {
    final chunk = Uint8List(want - filled);
    final n = await reader.readInto(chunk, chunk.length);
    if (n <= 0) break;
    buffer.setRange(filled, filled + n, chunk);
    filled += n;
  }
  return filled == want ? buffer : Uint8List.sublistView(buffer, 0, filled);
}

bool _isZip(Uint8List p) =>
    p.length >= 4 &&
    p[0] == 0x50 &&
    p[1] == 0x4B &&
    ((p[2] == 0x03 && p[3] == 0x04) || (p[2] == 0x05 && p[3] == 0x06));

Future<TextSniffResult> _sniffZip(ChunkReader reader, int size) async {
  const limits = CompanionTextLimits.zipLimits;
  try {
    final directory = await readZipDirectory(reader, size, limits: limits);
    var total = 0;
    for (final e in directory.entries) {
      total += e.uncompressedSize;
      final expands =
          e.uncompressedSize > limits.ratioFloorBytes &&
          e.uncompressedSize > e.compressedSize * limits.maxCompressionRatio;
      if (e.uncompressedSize > limits.maxEntryBytes ||
          total > limits.maxTotalBytes ||
          expands) {
        return const TextSniffRefused(TextRefusal.archiveLimits);
      }
    }
    ZipCentralEntry? mimetype;
    var hasContainer = false;
    for (final e in directory.entries) {
      if (e.name == 'mimetype') mimetype ??= e;
      if (e.name == 'META-INF/container.xml') hasContainer = true;
    }
    if (mimetype == null || mimetype.isEncrypted) {
      return const TextSniffRefused(TextRefusal.unknown);
    }
    if (mimetype.method == 0) {
      if (mimetype.uncompressedSize != mimetype.compressedSize ||
          mimetype.uncompressedSize > 64) {
        return const TextSniffRefused(TextRefusal.unknown);
      }
      final at = await locateZipData(
        reader,
        mimetype,
        directory.centralDirectoryOffset,
      );
      final bytes = await readZipBytes(
        reader,
        at.start,
        mimetype.compressedSize,
      );
      return latin1.decode(bytes).trimRight() == _epubMimetype
          ? const TextSniffed(TextFormat.epub)
          : const TextSniffRefused(TextRefusal.unknown);
    }
    if (mimetype.method == 8 &&
        mimetype.uncompressedSize == _epubMimetype.length &&
        hasContainer) {
      return const TextSniffed(TextFormat.epub);
    }
    return const TextSniffRefused(TextRefusal.unknown);
  } on ZipArchiveException catch (e) {
    return TextSniffRefused(
      e.kind == ZipArchiveErrorKind.tooLarge
          ? TextRefusal.archiveLimits
          : TextRefusal.corrupt,
    );
  }
}

/// The PalmDB header is 78 bytes: type at offset 60 and creator at 64.
TextSniffResult? _sniffMobi(Uint8List p, int size) {
  if (p.length < 68) return null;
  final id = String.fromCharCodes(p.sublist(60, 68));
  if (id != 'BOOKMOBI' && id != 'TEXtREAd') return null;
  return size < 78
      ? const TextSniffRefused(TextRefusal.corrupt)
      : const TextSniffed(TextFormat.mobi);
}

/// Decides whether [prefix] (the start of a file) is text.
TextSniffResult sniffTextBytes(Uint8List prefix) {
  const text = TextSniffed(TextFormat.txt);
  const notText = TextSniffRefused(TextRefusal.unknown);
  if (prefix.length >= 3 &&
      prefix[0] == 0xEF &&
      prefix[1] == 0xBB &&
      prefix[2] == 0xBF) {
    final rest = Uint8List.sublistView(prefix, 3);
    return _controlShareOk(rest) && !_isWebPage(rest) ? text : notText;
  }
  if (prefix.length >= 2 &&
      ((prefix[0] == 0xFF && prefix[1] == 0xFE) ||
          (prefix[0] == 0xFE && prefix[1] == 0xFF))) {
    return _utf16ControlShareOk(prefix, 2, prefix[0] == 0xFF) ? text : notText;
  }
  if (prefix.contains(0)) {
    final little = bareUtf16Endian(prefix);
    return little != null && _utf16ControlShareOk(prefix, 0, little)
        ? text
        : notText;
  }
  // UTF-8 or legacy 8-bit text: only the control character guard applies.
  return _controlShareOk(prefix) && !_isWebPage(prefix) ? text : notText;
}

/// Whether [p] (without a byte-order mark) begins like an HTML document.
bool _isWebPage(Uint8List p) => _webPageStart.hasMatch(
  latin1.decode(Uint8List.sublistView(p, 0, p.length < 256 ? p.length : 256)),
);

final _webPageStart = RegExp(
  r'^\s*<(!doctype\s+html|html)[\s>]',
  caseSensitive: false,
);

/// Control characters other than tab, line feed, form feed and carriage
/// return, as a share of the bytes: at most 2 percent; a NUL fails at once.
bool _controlShareOk(Uint8List p) {
  var control = 0;
  for (final b in p) {
    if (b == 0) return false;
    if ((b < 0x20 && b != 0x09 && b != 0x0A && b != 0x0C && b != 0x0D) ||
        b == 0x7F) {
      control++;
    }
  }
  return control * 50 <= p.length;
}

/// Whether the zero bytes of [p] sit at one byte parity only, as in UTF-16
/// Latin text: true for little endian (zeros at odd offsets), false for big
/// endian, null when it does not look like UTF-16.
bool? bareUtf16Endian(Uint8List p) {
  if (p.length < 4) return null;
  var odd = 0;
  var even = 0;
  for (var i = 0; i < p.length; i++) {
    if (p[i] == 0) {
      if (i.isOdd) {
        odd++;
      } else {
        even++;
      }
    }
  }
  final half = p.length ~/ 2;
  if (odd * 10 >= half * 4 && even * 100 <= half) return true;
  if (even * 10 >= half * 4 && odd * 100 <= half) return false;
  return null;
}

bool _utf16ControlShareOk(Uint8List p, int start, bool little) {
  var units = 0;
  var control = 0;
  for (var i = start; i + 1 < p.length; i += 2) {
    final u = little ? p[i] | (p[i + 1] << 8) : (p[i] << 8) | p[i + 1];
    units++;
    if ((u < 0x20 && u != 9 && u != 10 && u != 12 && u != 13) || u == 0x7F) {
      control++;
    }
  }
  return units > 0 && control * 50 <= units;
}
