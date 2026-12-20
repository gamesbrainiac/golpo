/// Reading the central directory of a zip archive and deciding, entry by
/// entry, what a zip import may extract (add-library design decision 6).
///
/// Pure Dart over a [ChunkReader]: nothing here writes a byte. The importer
/// in `zip_import.dart` extracts what [planZipExtraction] accepts.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../metadata_reader.dart';
import '../normalize.dart';
import 'import_file_system.dart';

/// Bounds that keep a hostile or enormous archive from running away. The
/// design leaves the numbers open; these are chosen so a real audiobook
/// archive (hundreds of parts, several gigabytes, audio that barely
/// compresses) always fits while a zip bomb does not.
final class ZipImportLimits {
  const ZipImportLimits({
    this.maxEntries = 10000,
    this.maxEntryBytes = 0xFFFFFFFE,
    this.maxTotalBytes = 20 * 1024 * 1024 * 1024,
    this.maxCompressionRatio = 100,
    this.ratioFloorBytes = 1024 * 1024,
    this.maxCentralDirectoryBytes = 4 * 1024 * 1024,
    this.maxDepth = 8,
  });

  /// Most entries (files, folders, everything) the central directory may
  /// list.
  final int maxEntries;

  /// Largest declared uncompressed size of one extracted entry. The default
  /// is the largest size a zip without zip64 can declare (zip64 is refused).
  final int maxEntryBytes;

  /// Largest declared uncompressed size of everything extracted.
  final int maxTotalBytes;

  /// Largest uncompressed-to-compressed ratio of one extracted entry larger
  /// than [ratioFloorBytes]. Audio compresses by a few percent at most; a
  /// ratio of 100 only comes from padding, which is what a zip bomb is.
  final int maxCompressionRatio;

  /// Entries up to this uncompressed size are not ratio-checked (a tiny
  /// text-like file may legitimately compress well).
  final int ratioFloorBytes;

  /// Largest central directory read into memory.
  final int maxCentralDirectoryBytes;

  /// Deepest folder nesting of an extracted entry (`a/b/c.mp3` is depth 2),
  /// the same bound as [FolderImportLimits.maxDepth].
  final int maxDepth;
}

/// Why an archive cannot be imported at all.
enum ZipArchiveErrorKind {
  /// Not a zip, truncated, inconsistent headers, corrupt data or a CRC
  /// mismatch.
  corrupt,

  /// Password protected: an entry that would be extracted is encrypted.
  encrypted,

  /// A zip feature Golpo does not read: zip64, split archives, compression
  /// methods other than stored and deflate.
  unsupported,

  /// Over [ZipImportLimits] (entry count, sizes, compression ratio).
  tooLarge,
}

/// Thrown while reading or extracting an archive that cannot be imported.
final class ZipArchiveException implements Exception {
  const ZipArchiveException(this.kind, this.message);

  /// Machine-readable reason.
  final ZipArchiveErrorKind kind;

  /// Human-readable detail for logs.
  final String message;

  @override
  String toString() => 'ZipArchiveException(${kind.name}): $message';
}

/// One record of the central directory.
final class ZipCentralEntry {
  const ZipCentralEntry({
    required this.rawName,
    required this.name,
    required this.versionMadeBy,
    required this.flags,
    required this.method,
    required this.crc32,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.localHeaderOffset,
    required this.externalAttributes,
  });

  /// The name bytes as stored.
  final Uint8List rawName;

  /// The decoded name, or null when the bytes are not valid text.
  final String? name;

  final int versionMadeBy;
  final int flags;
  final int method;
  final int crc32;
  final int compressedSize;
  final int uncompressedSize;
  final int localHeaderOffset;
  final int externalAttributes;

  /// Encrypted (traditional or strong encryption, or the AES method).
  bool get isEncrypted => flags & 0x41 != 0 || method == 99;

  /// A folder entry (trailing `/` or the DOS directory attribute).
  bool get isDirectory =>
      (name?.endsWith('/') ?? false) || externalAttributes & 0x10 != 0;

  /// The Unix file mode, when the archive was made on Unix.
  int? get unixMode =>
      versionMadeBy >> 8 == 3 ? (externalAttributes >>> 16) & 0xFFFF : null;

  /// The name for messages: control characters shown as `?`.
  String get displayName {
    final text = name ?? latin1.decode(rawName);
    return String.fromCharCodes([
      for (final r in text.runes) _isControl(r) ? 0x3F : r,
    ]);
  }
}

/// The central directory of an archive.
final class ZipDirectory {
  const ZipDirectory({
    required this.entries,
    required this.centralDirectoryOffset,
    this.centralDirectorySize,
    this.endRecordOffset,
  });

  /// Records in central directory order.
  final List<ZipCentralEntry> entries;

  /// Where the central directory starts; entry data must end before it.
  final int centralDirectoryOffset;

  /// The central directory's size from the end record (null when unknown).
  final int? centralDirectorySize;

  /// Where the end of central directory record starts (null when unknown).
  final int? endRecordOffset;
}

const _eocdSignature = 0x06054b50;
const _centralSignature = 0x02014b50;
const _localSignature = 0x04034b50;
const _eocdSize = 22;
const _centralSize = 46;
const _localSize = 30;

/// Reads exactly [length] bytes at [offset], or throws a corrupt-archive
/// error when the archive ends first.
Future<Uint8List> readZipBytes(
  ChunkReader reader,
  int offset,
  int length,
) async {
  final out = Uint8List(length);
  await reader.setPosition(offset);
  var filled = 0;
  while (filled < length) {
    final chunk = Uint8List(length - filled);
    final n = await reader.readInto(chunk, chunk.length);
    if (n == 0) {
      throw const ZipArchiveException(
        ZipArchiveErrorKind.corrupt,
        'The archive ends early.',
      );
    }
    out.setRange(filled, filled + n, chunk);
    filled += n;
  }
  return out;
}

/// Reads and checks the end record and the central directory of the
/// archive of [archiveLength] bytes behind [reader]. Throws
/// [ZipArchiveException]; I/O errors of [reader] pass through as
/// [ImportIoException].
Future<ZipDirectory> readZipDirectory(
  ChunkReader reader,
  int archiveLength, {
  ZipImportLimits limits = const ZipImportLimits(),
}) async {
  ZipArchiveException corrupt(String m) =>
      ZipArchiveException(ZipArchiveErrorKind.corrupt, m);
  if (archiveLength < _eocdSize) throw corrupt('Too short for a zip.');
  final tailLength = math.min(archiveLength, _eocdSize + 0xFFFF);
  final tailStart = archiveLength - tailLength;
  final tail = await readZipBytes(reader, tailStart, tailLength);
  final t = ByteData.sublistView(tail);
  var at = -1;
  for (var i = tailLength - _eocdSize; i >= 0; i--) {
    if (t.getUint32(i, Endian.little) == _eocdSignature &&
        i + _eocdSize + t.getUint16(i + 20, Endian.little) == tailLength) {
      at = i;
      break;
    }
  }
  if (at < 0) throw corrupt('No end of central directory record.');
  final disk = t.getUint16(at + 4, Endian.little);
  final cdDisk = t.getUint16(at + 6, Endian.little);
  final onDisk = t.getUint16(at + 8, Endian.little);
  final count = t.getUint16(at + 10, Endian.little);
  final cdSize = t.getUint32(at + 12, Endian.little);
  final cdOffset = t.getUint32(at + 16, Endian.little);
  if (count == 0xFFFF || cdSize == 0xFFFFFFFF || cdOffset == 0xFFFFFFFF) {
    throw const ZipArchiveException(
      ZipArchiveErrorKind.unsupported,
      'Zip64 archives are not supported.',
    );
  }
  if (disk != 0 || cdDisk != 0 || onDisk != count) {
    throw const ZipArchiveException(
      ZipArchiveErrorKind.unsupported,
      'Split archives are not supported.',
    );
  }
  if (count > limits.maxEntries) {
    throw ZipArchiveException(
      ZipArchiveErrorKind.tooLarge,
      'The archive lists $count entries; the limit is ${limits.maxEntries}.',
    );
  }
  final eocdOffset = tailStart + at;
  if (cdOffset + cdSize > eocdOffset) {
    throw corrupt('The central directory overlaps its end record.');
  }
  if (cdSize > limits.maxCentralDirectoryBytes) {
    throw const ZipArchiveException(
      ZipArchiveErrorKind.tooLarge,
      'The central directory is too large.',
    );
  }
  final cd = await readZipBytes(reader, cdOffset, cdSize);
  final d = ByteData.sublistView(cd);
  final entries = <ZipCentralEntry>[];
  var p = 0;
  for (var i = 0; i < count; i++) {
    if (p + _centralSize > cdSize ||
        d.getUint32(p, Endian.little) != _centralSignature) {
      throw corrupt('Central directory record $i is damaged.');
    }
    final nameLength = d.getUint16(p + 28, Endian.little);
    final extraLength = d.getUint16(p + 30, Endian.little);
    final commentLength = d.getUint16(p + 32, Endian.little);
    final end = p + _centralSize + nameLength + extraLength + commentLength;
    if (end > cdSize) throw corrupt('Central directory record $i is cut off.');
    final compressed = d.getUint32(p + 20, Endian.little);
    final uncompressed = d.getUint32(p + 24, Endian.little);
    final offset = d.getUint32(p + 42, Endian.little);
    if (compressed == 0xFFFFFFFF ||
        uncompressed == 0xFFFFFFFF ||
        offset == 0xFFFFFFFF) {
      throw const ZipArchiveException(
        ZipArchiveErrorKind.unsupported,
        'Zip64 entries are not supported.',
      );
    }
    if (d.getUint16(p + 34, Endian.little) != 0) {
      throw const ZipArchiveException(
        ZipArchiveErrorKind.unsupported,
        'Split archives are not supported.',
      );
    }
    if (offset + _localSize > cdOffset) {
      throw corrupt('Entry $i starts outside the archive data.');
    }
    final flags = d.getUint16(p + 8, Endian.little);
    final rawName = Uint8List.fromList(
      cd.sublist(p + _centralSize, p + _centralSize + nameLength),
    );
    entries.add(
      ZipCentralEntry(
        rawName: rawName,
        name: _decodeName(rawName),
        versionMadeBy: d.getUint16(p + 4, Endian.little),
        flags: flags,
        method: d.getUint16(p + 10, Endian.little),
        crc32: d.getUint32(p + 16, Endian.little),
        compressedSize: compressed,
        uncompressedSize: uncompressed,
        localHeaderOffset: offset,
        externalAttributes: d.getUint32(p + 38, Endian.little),
      ),
    );
    p = end;
  }
  if (p != cdSize) throw corrupt('The central directory has trailing bytes.');
  return ZipDirectory(
    entries: entries,
    centralDirectoryOffset: cdOffset,
    centralDirectorySize: cdSize,
    endRecordOffset: eocdOffset,
  );
}

/// Names flagged as UTF-8 must be valid UTF-8. Unflagged names are CP437 by
/// the format, but many tools write UTF-8 without the flag: ASCII and valid
/// UTF-8 are accepted, anything else is not decoded (and the entry skipped
/// as unsafe) because its meaning differs between readers.
String? _decodeName(Uint8List bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}

/// Why an entry of an archive was skipped; the rest is still imported.
enum ZipEntrySkipReason {
  /// The path could escape the extraction directory or is not a safe file
  /// name: absolute, `..`, backslash, drive letter or `:`, empty segments,
  /// control or invisible characters, undecodable bytes, too long or too
  /// deep.
  unsafePath('unsafe path'),

  /// A symbolic link or another special file; links are never followed.
  link('link or special file'),

  /// The same name as an earlier entry, ignoring case and accents, or a
  /// name that is both a file and a folder.
  duplicateName('duplicate name');

  const ZipEntrySkipReason(this.label);

  /// Short English wording for the summary.
  final String label;
}

/// An entry left out for safety, with the reason.
final class SkippedZipEntry {
  const SkippedZipEntry(this.name, this.reason);

  /// The entry's name as shown to the user (control characters as `?`).
  final String name;
  final ZipEntrySkipReason reason;

  @override
  String toString() => 'SkippedZipEntry($name, ${reason.name})';
}

/// One file the import extracts.
final class PlannedZipFile {
  const PlannedZipFile(this.entry, this.segments);

  /// Its central directory record.
  final ZipCentralEntry entry;

  /// Its path below the extraction folder, one segment per folder level
  /// (the archive's single top folder, if any, already removed).
  final List<String> segments;
}

/// What [planZipExtraction] decided.
final class ZipExtractionPlan {
  const ZipExtractionPlan({
    required this.files,
    required this.skipped,
    required this.ignored,
    required this.topFolder,
  });

  /// Audio files and cover candidates to extract, in archive order.
  final List<PlannedZipFile> files;

  /// Entries left out for safety.
  final List<SkippedZipEntry> skipped;

  /// Names of entries left out because they are not audio or a cover image
  /// (or are operating-system litter such as `__MACOSX`).
  final List<String> ignored;

  /// The one folder every extracted file was in, removed from
  /// [PlannedZipFile.segments]; null when the files are not all in one.
  final String? topFolder;

  /// Declared uncompressed bytes of [files].
  int get totalBytes => files.fold(0, (s, f) => s + f.entry.uncompressedSize);

  /// Whether any audio file is extracted.
  bool get hasAudio =>
      files.any((f) => AudioFormat.fromExtension(f.segments.last) != null);
}

const _imageExtensions = {'jpg', 'jpeg', 'png'};
const _litter = {'__macosx', 'thumbs.db', 'desktop.ini'};

/// Decides what to extract from [entries]: supported audio and JPEG or PNG
/// images (the folder importer picks the cover from them); unsafe entries
/// are skipped, everything else ignored. Throws [ZipArchiveException] when
/// an extracted entry is encrypted, uses an unsupported method, has
/// inconsistent sizes or is over [limits]: the whole archive is then
/// refused before anything is written.
ZipExtractionPlan planZipExtraction(
  List<ZipCentralEntry> entries, {
  ZipImportLimits limits = const ZipImportLimits(),
}) {
  final files = <PlannedZipFile>[];
  final skipped = <SkippedZipEntry>[];
  final ignored = <String>[];
  final fileKeys = <String>{};
  final folderKeys = <String>{};
  var total = 0;
  for (final entry in entries) {
    final segments = _safeSegments(entry.name, limits);
    if (segments == null) {
      skipped.add(
        SkippedZipEntry(entry.displayName, ZipEntrySkipReason.unsafePath),
      );
      continue;
    }
    final type = (entry.unixMode ?? 0) & 0xF000;
    if (type != 0 && type != 0x8000 && type != 0x4000) {
      skipped.add(SkippedZipEntry(entry.displayName, ZipEntrySkipReason.link));
      continue;
    }
    final keys = [for (final s in segments) _key(s)];
    if (entry.isDirectory || type == 0x4000) {
      for (var i = 1; i <= keys.length; i++) {
        folderKeys.add(keys.take(i).join('/'));
      }
      continue;
    }
    final base = segments.last;
    final extension = base.contains('.')
        ? base.substring(base.lastIndexOf('.') + 1).toLowerCase()
        : '';
    if (segments.any(
          (s) => s.startsWith('.') || _litter.contains(s.toLowerCase()),
        ) ||
        (AudioFormat.fromExtension(base) == null &&
            !_imageExtensions.contains(extension))) {
      ignored.add(entry.displayName);
      continue;
    }
    final key = keys.join('/');
    var clash = fileKeys.contains(key) || folderKeys.contains(key);
    for (var i = 1; i < keys.length && !clash; i++) {
      clash = fileKeys.contains(keys.take(i).join('/'));
    }
    if (clash) {
      skipped.add(
        SkippedZipEntry(entry.displayName, ZipEntrySkipReason.duplicateName),
      );
      continue;
    }
    _checkExtractable(entry, limits);
    total += entry.uncompressedSize;
    if (total > limits.maxTotalBytes) {
      throw ZipArchiveException(
        ZipArchiveErrorKind.tooLarge,
        'The archive extracts to more than ${limits.maxTotalBytes} bytes.',
      );
    }
    fileKeys.add(key);
    for (var i = 1; i < keys.length; i++) {
      folderKeys.add(keys.take(i).join('/'));
    }
    files.add(PlannedZipFile(entry, segments));
  }

  // One folder holding everything becomes the extraction folder itself, so
  // `Book/01.mp3 ...` is one book named "Book", not a folder of one book.
  String? top;
  if (files.isNotEmpty && files.every((f) => f.segments.length > 1)) {
    final first = _key(files.first.segments.first);
    if (files.every((f) => _key(f.segments.first) == first)) {
      top = files.first.segments.first;
    }
  }
  return ZipExtractionPlan(
    files: top == null
        ? files
        : [
            for (final f in files)
              PlannedZipFile(f.entry, f.segments.sublist(1)),
          ],
    skipped: skipped,
    ignored: ignored,
    topFolder: top,
  );
}

void _checkExtractable(ZipCentralEntry entry, ZipImportLimits limits) {
  final name = entry.displayName;
  if (entry.isEncrypted) {
    throw ZipArchiveException(
      ZipArchiveErrorKind.encrypted,
      '"$name" is password protected.',
    );
  }
  if (entry.method != 0 && entry.method != 8) {
    throw ZipArchiveException(
      ZipArchiveErrorKind.unsupported,
      '"$name" uses compression method ${entry.method}.',
    );
  }
  if (entry.method == 0 && entry.compressedSize != entry.uncompressedSize) {
    throw ZipArchiveException(
      ZipArchiveErrorKind.corrupt,
      '"$name" is stored but its sizes differ.',
    );
  }
  if (entry.uncompressedSize > limits.maxEntryBytes) {
    throw ZipArchiveException(
      ZipArchiveErrorKind.tooLarge,
      '"$name" is larger than ${limits.maxEntryBytes} bytes.',
    );
  }
  if (entry.uncompressedSize > limits.ratioFloorBytes &&
      entry.uncompressedSize >
          entry.compressedSize * limits.maxCompressionRatio) {
    throw ZipArchiveException(
      ZipArchiveErrorKind.tooLarge,
      '"$name" expands more than ${limits.maxCompressionRatio} times.',
    );
  }
}

/// Case- and accent-insensitive key of a name segment: two names with the
/// same key would be the same file on a case-insensitive or normalising
/// file system.
String _key(String segment) => normalizeTitle(segment);

/// The segments of [name] when it is a safe relative path (a trailing `/`
/// of a folder entry dropped), else null.
List<String>? _safeSegments(String? name, ZipImportLimits limits) {
  if (name == null || name.isEmpty || name.length > 1024) return null;
  for (final r in name.runes) {
    if (_isControl(r) || _isInvisible(r)) return null;
  }
  if (name.contains(r'\') || name.contains(':') || name.startsWith('/')) {
    return null;
  }
  final path = name.endsWith('/') ? name.substring(0, name.length - 1) : name;
  final segments = path.split('/');
  if (segments.length > limits.maxDepth + 1) return null;
  for (final s in segments) {
    if (s.isEmpty || s == '.' || s == '..' || utf8.encode(s).length > 255) {
      return null;
    }
  }
  return segments;
}

/// The segments of [name] when it is a safe relative path, else null: the
/// rules [planZipExtraction] applies, shared with the companion-text EPUB
/// archive guard.
List<String>? zipSafeSegments(String? name, ZipImportLimits limits) =>
    _safeSegments(name, limits);

bool _isControl(int r) => r < 0x20 || (r >= 0x7F && r <= 0x9F);

/// Bidirectional overrides and zero-width characters, which make a name
/// look like another one.
bool _isInvisible(int r) =>
    (r >= 0x200B && r <= 0x200F) ||
    (r >= 0x202A && r <= 0x202E) ||
    (r >= 0x2066 && r <= 0x2069) ||
    r == 0xFEFF;

/// Where the data of [entry] lies, after checking its local header against
/// the central directory record (signature, name, method and encryption
/// must agree, as readers that trust the local header would otherwise see
/// another file).
Future<({int start, int end})> locateZipData(
  ChunkReader reader,
  ZipCentralEntry entry,
  int centralDirectoryOffset,
) async {
  ZipArchiveException corrupt(String m) =>
      ZipArchiveException(ZipArchiveErrorKind.corrupt, m);
  final header = await readZipBytes(
    reader,
    entry.localHeaderOffset,
    _localSize,
  );
  final h = ByteData.sublistView(header);
  if (h.getUint32(0, Endian.little) != _localSignature) {
    throw corrupt('"${entry.displayName}" has no local header.');
  }
  final nameLength = h.getUint16(26, Endian.little);
  final extraLength = h.getUint16(28, Endian.little);
  final flags = h.getUint16(6, Endian.little);
  if (h.getUint16(8, Endian.little) != entry.method ||
      (flags & 0x41) != (entry.flags & 0x41) ||
      nameLength != entry.rawName.length) {
    throw corrupt('"${entry.displayName}" has a mismatched local header.');
  }
  final name = await readZipBytes(
    reader,
    entry.localHeaderOffset + _localSize,
    nameLength,
  );
  for (var i = 0; i < nameLength; i++) {
    if (name[i] != entry.rawName[i]) {
      throw corrupt('"${entry.displayName}" has a mismatched local name.');
    }
  }
  final start = entry.localHeaderOffset + _localSize + nameLength + extraLength;
  final end = start + entry.compressedSize;
  if (end > centralDirectoryOffset) {
    throw corrupt('"${entry.displayName}" runs past the archive data.');
  }
  return (start: start, end: end);
}
