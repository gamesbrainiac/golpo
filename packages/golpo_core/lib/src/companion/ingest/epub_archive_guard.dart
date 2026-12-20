/// The strict EPUB archive reader of add-companion-texts (task 1.4; design
/// D3 "Format sniffing and limits" and D15 "Security summary"; spec
/// "Archive safety for EPUB files").
///
/// [EpubArchiveGuard] reads an EPUB (a zip) with the shared zip reader of
/// `library/import/zip_archive.dart`, validates the WHOLE central directory
/// and every local header before a byte is written, then streams only the
/// allowlisted entries into a caller-given staging directory, re-checking
/// every limit on the bytes it actually inflates. Any refusal or error
/// removes everything it staged: the staging directory is left empty.
///
/// What refuses the whole file and what is only skipped (the design names
/// the limits but not the allowlist; where it leaves a choice open the
/// stricter option was taken):
///
/// * refused as unsafe ([TextRefusal.unsafe], "This file looks unsafe"):
///   any entry, extracted or not, whose name is unsafe (absolute, a drive
///   letter or `:`, `..` or `.` or empty segments, a backslash, control,
///   invisible, bidirectional, combining or other canonically decomposable
///   characters, whitespace other than a space, a leading byte-order mark, a segment ending in a dot or
///   a space, undecodable bytes, longer than 1024 characters, a segment over
///   255 bytes, deeper than [ZipImportLimits.maxDepth]); a symbolic link,
///   device, FIFO or socket entry; a nested archive (by extension, or an
///   extracted entry whose bytes start with an archive signature); two
///   entries that would land on the same staged path (exact duplicates,
///   case or accent variants) or a name that is both a file and a folder;
///   a folder entry holding data; entries whose bytes overlap; data before
///   the first entry;
/// * refused for the limits ([TextRefusal.archiveLimits], the same "This
///   file looks unsafe" message): more than 10,000 entries, an entry over
///   50 MB, more than 400 MB in all, a compression ratio over 200:1 (per
///   entry and for the whole archive, above [epubRatioFloorBytes]), an
///   entry that inflates to more bytes than it declares;
/// * refused as unreadable ([TextRefusal.corrupt], "This book could not be
///   read"): a damaged or truncated archive, zip64 (in the end record, an
///   entry, a local header, or a zip64 record between the directory and the
///   end record), split archives, password-protected entries, compression
///   methods other than stored and deflate, a local header that disagrees
///   with the directory, a CRC mismatch, an entry shorter than it declares,
///   an archive with nothing to extract;
/// * skipped silently (never written): folder entries, hidden files and
///   `__MACOSX` litter, `META-INF/` files other than the six names in
///   [epubMetaInfFiles], and every file whose extension is not in
///   [epubContentExtensions] (scripts, executables, fonts, SVG, audio,
///   video, anything unknown).
///
/// Data descriptors (general purpose flag bit 3) are accepted: sizes and
/// CRC come from the central directory and are verified on the inflated
/// bytes, so the local copies are not needed.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../../library/backup/zip_stream_writer.dart' show zipCrc32Update;
import '../../../library/import/import_file_system.dart';
import '../../../library/import/zip_archive.dart';
import '../../../library/import/zip_import.dart'
    show ZipInflater, ZipInflaterFactory, zipInflateSliceSize, zipReadChunkSize;
import '../../../library/normalize.dart';
import 'limits.dart';
import 'sniff.dart' show TextRefusal;

/// Entries up to this declared uncompressed size are not ratio-checked, and
/// neither is a whole archive expanding to no more than this. Not a design
/// number: deflate never expands more than 1032 times, so an entry this size
/// can hold at most 64 KiB, and a tiny style sheet or chapter may compress
/// well beyond 200:1 legitimately. Stricter than the 1 MiB floor the sniffer
/// and the audio import use.
const epubRatioFloorBytes = 64 * 1024;

/// The `META-INF/` files an EPUB may carry (the OCF reserved names); they
/// are extracted, every other file in `META-INF/` is skipped. The DRM check
/// (task 1.6) reads `encryption.xml` and `rights.xml` from staging.
const epubMetaInfFiles = {
  'META-INF/container.xml',
  'META-INF/encryption.xml',
  'META-INF/manifest.xml',
  'META-INF/metadata.xml',
  'META-INF/rights.xml',
  'META-INF/signatures.xml',
};

/// Extensions (lower case) of the content files extracted outside
/// `META-INF/`: content documents, the package document and table of
/// contents, style sheets and raster images. Fonts are skipped because the
/// reader uses its own serif or sans family (text-reader spec), SVG because
/// it can carry scripts and the image path decodes raster images only.
const epubContentExtensions = {
  'css',
  'gif',
  'htm',
  'html',
  'jpeg',
  'jpg',
  'ncx',
  'opf',
  'png',
  'webp',
  'xht',
  'xhtml',
  'xml',
};

/// Extensions (lower case) of archives; an entry with one of them refuses
/// the whole file, whether or not it would be extracted. Nested archives
/// are never opened.
const epubNestedArchiveExtensions = {
  '7z',
  'apk',
  'bz2',
  'cab',
  'cbz',
  'epub',
  'gz',
  'jar',
  'kepub',
  'lz',
  'lzma',
  'rar',
  'tar',
  'tbz',
  'tbz2',
  'tgz',
  'txz',
  'xz',
  'z',
  'zip',
  'zipx',
  'zst',
};

/// The precise reason of an [EpubArchiveRefused], each mapped to the
/// user-facing [TextRefusal].
enum EpubArchiveProblem {
  /// Nothing at the archive path.
  missing(TextRefusal.unreadable),

  /// Over [CompanionTextLimits.maxFileBytes].
  fileTooLarge(TextRefusal.tooLarge),

  /// Zero bytes.
  empty(TextRefusal.empty),

  /// Reading the archive failed.
  unreadable(TextRefusal.unreadable),

  /// Damaged, truncated or inconsistent; or nothing to extract.
  corrupt(TextRefusal.corrupt),

  /// Zip64, split archives, compression methods other than stored and
  /// deflate.
  unsupported(TextRefusal.corrupt),

  /// A password-protected entry.
  encrypted(TextRefusal.corrupt),

  /// An extracted entry whose bytes do not match its CRC-32 or that is
  /// shorter than it declares.
  checksumMismatch(TextRefusal.corrupt),

  /// An unsafe entry name.
  unsafeName(TextRefusal.unsafe),

  /// A symbolic link, device, FIFO or socket entry, or a folder entry
  /// holding data.
  specialEntry(TextRefusal.unsafe),

  /// An archive inside the archive.
  nestedArchive(TextRefusal.unsafe),

  /// Two entries that would land on the same staged path, or a name that
  /// is both a file and a folder.
  duplicateName(TextRefusal.unsafe),

  /// Entries sharing bytes, or bytes before the first entry.
  overlappingEntries(TextRefusal.unsafe),

  /// More than [CompanionTextLimits.maxArchiveEntries] entries.
  tooManyEntries(TextRefusal.archiveLimits),

  /// An entry over [CompanionTextLimits.maxArchiveEntryBytes].
  entryTooLarge(TextRefusal.archiveLimits),

  /// More than [CompanionTextLimits.maxArchiveExpansionBytes] in all.
  expansionTooLarge(TextRefusal.archiveLimits),

  /// A compression ratio over [CompanionTextLimits.maxCompressionRatio].
  compressionRatio(TextRefusal.archiveLimits),

  /// An entry inflating to more bytes than it declares.
  largerThanDeclared(TextRefusal.archiveLimits),

  /// Writing to staging failed (for example no space).
  writeFailed(TextRefusal.unreadable);

  const EpubArchiveProblem(this.refusal);

  /// The user-facing refusal.
  final TextRefusal refusal;
}

/// One file written to staging.
final class StagedEpubFile {
  const StagedEpubFile({
    required this.name,
    required this.path,
    required this.sizeBytes,
  });

  /// Its name in the archive (`OEBPS/chapter1.xhtml`).
  final String name;

  /// Its absolute path in staging.
  final String path;

  /// Its size, checked against the archive's declaration and CRC.
  final int sizeBytes;

  @override
  String toString() => 'StagedEpubFile($name, $sizeBytes)';
}

/// What [EpubArchiveGuard.extract] decided.
sealed class EpubArchiveResult {
  const EpubArchiveResult();
}

/// Every allowlisted entry is in staging.
final class EpubArchiveStaged extends EpubArchiveResult {
  const EpubArchiveStaged({
    required this.stagingDirectory,
    required this.files,
    required this.skipped,
  });

  final String stagingDirectory;

  /// The staged files in archive order.
  final List<StagedEpubFile> files;

  /// Display names of file entries left out (not on the allowlist).
  final List<String> skipped;

  /// Bytes staged.
  int get totalBytes => files.fold(0, (s, f) => s + f.sizeBytes);

  @override
  String toString() => 'EpubArchiveStaged(${files.length} files)';
}

/// The archive is refused; staging holds nothing.
final class EpubArchiveRefused extends EpubArchiveResult {
  const EpubArchiveRefused(
    this.problem,
    this.detail, {
    required this.bytesWritten,
  });

  final EpubArchiveProblem problem;

  /// English detail for logs (entry names shown with control characters as
  /// `?`); never shown to the user.
  final String detail;

  /// Bytes written to staging before the refusal (all removed again); zero
  /// when the archive was refused before extraction began.
  final int bytesWritten;

  /// The user-facing refusal.
  TextRefusal get reason => problem.refusal;

  /// The user-facing message.
  String get message => reason.message;

  /// The localisation key of [message].
  String get messageKey => reason.messageKey;

  @override
  String toString() => 'EpubArchiveRefused(${problem.name}: $detail)';
}

/// Reads EPUB archives strictly into a staging directory.
final class EpubArchiveGuard {
  const EpubArchiveGuard({
    required ImportFileSystem fileSystem,
    required ZipInflaterFactory inflater,
    this.limits = CompanionTextLimits.zipLimits,
    this.maxFileBytes = CompanionTextLimits.maxFileBytes,
  }) : _fs = fileSystem,
       _newInflater = inflater;

  final ImportFileSystem _fs;
  final ZipInflaterFactory _newInflater;

  /// Entry count, entry size, total size, ratio, depth and directory size
  /// limits; [ZipImportLimits.ratioFloorBytes] is not used (see
  /// [epubRatioFloorBytes]).
  final ZipImportLimits limits;

  /// Largest archive accepted.
  final int maxFileBytes;

  /// Validates the archive at [archivePath] and extracts its allowlisted
  /// entries below [stagingDirectory], an absolute `/`-separated path
  /// without `.` or `..` segments that is empty or missing (it is created).
  /// Never throws for any archive content; throws [ArgumentError] for an
  /// invalid or non-empty [stagingDirectory] before anything is read.
  Future<EpubArchiveResult> extract({
    required String archivePath,
    required String stagingDirectory,
  }) async {
    final staging = _checkStaging(stagingDirectory);
    final existing = await _fs.stat(staging);
    if (existing != null) {
      if (existing.isFile || (await _fs.list(staging)).isNotEmpty) {
        throw ArgumentError.value(
          stagingDirectory,
          'stagingDirectory',
          'must be an empty directory',
        );
      }
    } else {
      await _fs.createDirectory(staging, recursive: true);
    }
    final run = _Run(this, staging);
    try {
      return await run.extract(archivePath);
    } on _Refusal catch (e) {
      return run.refuse(e.problem, e.detail);
    } on ZipArchiveException catch (e) {
      return run.refuse(switch (e.kind) {
        ZipArchiveErrorKind.corrupt => EpubArchiveProblem.corrupt,
        ZipArchiveErrorKind.encrypted => EpubArchiveProblem.encrypted,
        ZipArchiveErrorKind.unsupported => EpubArchiveProblem.unsupported,
        ZipArchiveErrorKind.tooLarge => EpubArchiveProblem.tooManyEntries,
      }, e.message);
    } on _WriteFailed catch (e) {
      return run.refuse(EpubArchiveProblem.writeFailed, e.error.message);
    } on ImportIoException catch (e) {
      return run.refuse(EpubArchiveProblem.unreadable, e.message);
    } on Object catch (e) {
      // Any other failure on hostile bytes (a range error in a malformed
      // header, an inflater error) is a damaged archive.
      return run.refuse(EpubArchiveProblem.corrupt, '$e');
    } finally {
      await run.close();
    }
  }

  static String _checkStaging(String path) {
    final segments = path.split('/');
    if (!path.startsWith('/') ||
        path.length == 1 ||
        path.contains(r'\') ||
        segments.skip(1).any((s) => s.isEmpty || s == '.' || s == '..')) {
      throw ArgumentError.value(
        path,
        'stagingDirectory',
        'must be an absolute normalised path',
      );
    }
    return path;
  }
}

final class _Refusal implements Exception {
  const _Refusal(this.problem, this.detail);
  final EpubArchiveProblem problem;
  final String detail;
}

final class _WriteFailed implements Exception {
  const _WriteFailed(this.error);
  final ImportIoException error;
}

/// One entry to extract.
final class _Planned {
  const _Planned(this.entry, this.segments);
  final ZipCentralEntry entry;
  final List<String> segments;
}

/// The state of one [EpubArchiveGuard.extract] call.
final class _Run {
  _Run(this._guard, this._staging);

  final EpubArchiveGuard _guard;
  final String _staging;
  ChunkReader? _reader;
  var _bytesWritten = 0;
  var _wroteAnything = false;

  ImportFileSystem get _fs => _guard._fs;
  ZipImportLimits get _limits => _guard.limits;

  Future<EpubArchiveResult> extract(String archivePath) async {
    final info = await _fs.stat(archivePath);
    if (info == null || !info.isFile) {
      throw const _Refusal(EpubArchiveProblem.missing, 'No archive there.');
    }
    final size = info.sizeBytes;
    if (size > _guard.maxFileBytes) {
      throw _Refusal(
        EpubArchiveProblem.fileTooLarge,
        'The archive has $size bytes; the limit is ${_guard.maxFileBytes}.',
      );
    }
    if (size <= 0) {
      throw const _Refusal(EpubArchiveProblem.empty, 'The archive is empty.');
    }
    final reader = _reader = await _fs.openRead(archivePath);

    // 1. The central directory, under the shared reader's own checks (entry
    // count before the directory is read, zip64 and split archives refused).
    final directory = await readZipDirectory(reader, size, limits: _limits);
    _checkEndRecord(directory);

    // 2. Every entry, before anything is located or written.
    final skipped = <String>[];
    final planned = _plan(directory.entries, skipped);

    // 3. Every local header, and no two entries sharing bytes.
    final ranges = await _locate(reader, directory);

    // 4. Extraction of the allowlisted entries.
    final files = <StagedEpubFile>[];
    for (final p in planned) {
      files.add(await _extract(reader, p, ranges[p.entry]!));
    }
    if (files.isEmpty) {
      throw const _Refusal(
        EpubArchiveProblem.corrupt,
        'The archive holds nothing to read.',
      );
    }
    return EpubArchiveStaged(
      stagingDirectory: _staging,
      files: files,
      skipped: skipped,
    );
  }

  /// The end record must follow the central directory directly: nothing
  /// (a zip64 end record or locator, hidden data) may sit between them.
  void _checkEndRecord(ZipDirectory directory) {
    final size = directory.centralDirectorySize;
    final end = directory.endRecordOffset;
    if (size == null ||
        end == null ||
        directory.centralDirectoryOffset + size != end) {
      throw const _Refusal(
        EpubArchiveProblem.unsupported,
        'Data between the central directory and its end record (zip64?).',
      );
    }
  }

  /// Classifies every entry; throws [_Refusal] for the first that refuses
  /// the file, returns the entries to extract.
  List<_Planned> _plan(List<ZipCentralEntry> entries, List<String> skipped) {
    final planned = <_Planned>[];
    final fileKeys = <String>{};
    final folderKeys = <String>{};
    var total = 0;
    var totalCompressed = 0;
    for (final entry in entries) {
      final name = entry.displayName;
      final segments = zipSafeSegments(entry.name, _limits);
      if (segments == null || !_roundTrips(entry) || !_strictName(segments)) {
        throw _Refusal(
          EpubArchiveProblem.unsafeName,
          '"$name" is not a safe name.',
        );
      }
      final type = (entry.externalAttributes >>> 16) & 0xF000;
      if (type != 0 && type != 0x8000 && type != 0x4000) {
        throw _Refusal(
          EpubArchiveProblem.specialEntry,
          '"$name" is a link or special file.',
        );
      }
      if (entry.isEncrypted) {
        throw _Refusal(
          EpubArchiveProblem.encrypted,
          '"$name" is password protected.',
        );
      }
      if (entry.method != 0 && entry.method != 8) {
        throw _Refusal(
          EpubArchiveProblem.unsupported,
          '"$name" uses compression method ${entry.method}.',
        );
      }
      if (entry.method == 0 && entry.compressedSize != entry.uncompressedSize) {
        throw _Refusal(
          EpubArchiveProblem.corrupt,
          '"$name" is stored but its sizes differ.',
        );
      }
      final keys = [for (final s in segments) _key(s)];
      if (entry.isDirectory || type == 0x4000) {
        if (entry.uncompressedSize != 0 || entry.compressedSize > 2) {
          throw _Refusal(
            EpubArchiveProblem.specialEntry,
            'The folder "$name" holds data.',
          );
        }
        for (var i = 1; i <= keys.length; i++) {
          final k = keys.take(i).join('/');
          if (fileKeys.contains(k)) {
            throw _Refusal(
              EpubArchiveProblem.duplicateName,
              '"$name" is both a file and a folder.',
            );
          }
          folderKeys.add(k);
        }
        continue;
      }
      if (epubNestedArchiveExtensions.contains(_extension(segments.last))) {
        throw _Refusal(
          EpubArchiveProblem.nestedArchive,
          '"$name" is an archive inside the archive.',
        );
      }
      final key = keys.join('/');
      if (fileKeys.contains(key) || folderKeys.contains(key)) {
        throw _Refusal(
          EpubArchiveProblem.duplicateName,
          '"$name" has the same name as another entry.',
        );
      }
      for (var i = 1; i < keys.length; i++) {
        final k = keys.take(i).join('/');
        if (fileKeys.contains(k)) {
          throw _Refusal(
            EpubArchiveProblem.duplicateName,
            '"$name" is inside a file.',
          );
        }
        folderKeys.add(k);
      }
      fileKeys.add(key);
      _checkSizes(entry);
      total += entry.uncompressedSize;
      totalCompressed += entry.compressedSize;
      if (total > _limits.maxTotalBytes) {
        throw _Refusal(
          EpubArchiveProblem.expansionTooLarge,
          'The archive expands to more than ${_limits.maxTotalBytes} bytes.',
        );
      }
      if (_allowed(segments)) {
        planned.add(_Planned(entry, segments));
      } else {
        skipped.add(name);
      }
    }
    if (total > epubRatioFloorBytes &&
        total > totalCompressed * _limits.maxCompressionRatio) {
      throw _Refusal(
        EpubArchiveProblem.compressionRatio,
        'The archive expands more than ${_limits.maxCompressionRatio} times.',
      );
    }
    return planned;
  }

  void _checkSizes(ZipCentralEntry entry) {
    final name = entry.displayName;
    if (entry.uncompressedSize > _limits.maxEntryBytes) {
      throw _Refusal(
        EpubArchiveProblem.entryTooLarge,
        '"$name" is larger than ${_limits.maxEntryBytes} bytes.',
      );
    }
    if (entry.uncompressedSize > epubRatioFloorBytes &&
        entry.uncompressedSize >
            entry.compressedSize * _limits.maxCompressionRatio) {
      throw _Refusal(
        EpubArchiveProblem.compressionRatio,
        '"$name" expands more than ${_limits.maxCompressionRatio} times.',
      );
    }
  }

  /// Checks every entry's local header against its central record and that
  /// the entries (local header to end of data) neither overlap nor leave
  /// bytes before the first one. Returns the data range of every entry.
  Future<Map<ZipCentralEntry, ({int start, int end})>> _locate(
    ChunkReader reader,
    ZipDirectory directory,
  ) async {
    final ranges = Map<ZipCentralEntry, ({int start, int end})>.identity();
    final spans = <({int start, int end})>[];
    for (final entry in directory.entries) {
      final range = await locateZipData(
        reader,
        entry,
        directory.centralDirectoryOffset,
      );
      final h = ByteData.sublistView(
        await readZipBytes(reader, entry.localHeaderOffset, 30),
      );
      final localCrc = h.getUint32(14, Endian.little);
      final localCompressed = h.getUint32(18, Endian.little);
      final localSize = h.getUint32(22, Endian.little);
      if (localCompressed == 0xFFFFFFFF || localSize == 0xFFFFFFFF) {
        throw _Refusal(
          EpubArchiveProblem.unsupported,
          '"${entry.displayName}" has a zip64 local header.',
        );
      }
      // With a data descriptor (bit 3) the local copies may be zero; the
      // central values are used and checked on the inflated bytes.
      if (entry.flags & 0x08 == 0 &&
          (localCrc != entry.crc32 ||
              localCompressed != entry.compressedSize ||
              localSize != entry.uncompressedSize)) {
        throw _Refusal(
          EpubArchiveProblem.corrupt,
          '"${entry.displayName}" has a mismatched local header.',
        );
      }
      ranges[entry] = range;
      spans.add((start: entry.localHeaderOffset, end: range.end));
    }
    spans.sort((a, b) => a.start.compareTo(b.start));
    if (spans.isNotEmpty && spans.first.start != 0) {
      throw const _Refusal(
        EpubArchiveProblem.overlappingEntries,
        'The archive has data before its first entry.',
      );
    }
    for (var i = 1; i < spans.length; i++) {
      if (spans[i].start < spans[i - 1].end) {
        throw const _Refusal(
          EpubArchiveProblem.overlappingEntries,
          'Two entries share their bytes.',
        );
      }
    }
    return ranges;
  }

  /// Streams one entry into staging: one read chunk and one inflated slice
  /// in memory at most; never more bytes written than the entry declares or
  /// the archive may expand to; CRC and size checked at the end.
  Future<StagedEpubFile> _extract(
    ChunkReader reader,
    _Planned planned,
    ({int start, int end}) range,
  ) async {
    final entry = planned.entry;
    final name = entry.displayName;
    final target = _target(planned.segments);
    final parent = target.substring(0, target.lastIndexOf('/'));
    _wroteAnything = true;
    if (parent != _staging) {
      await _write(() => _fs.createDirectory(parent, recursive: true));
    }
    final writer = await _write(() => _fs.createWrite(target));
    try {
      final inflater = entry.method == 8 ? _guard._newInflater() : null;
      final head = BytesBuilder(copy: true);
      var headChecked = false;
      var crc = 0;
      var written = 0;

      void checkHead() {
        headChecked = true;
        if (_isArchiveSignature(head.takeBytes())) {
          throw _Refusal(
            EpubArchiveProblem.nestedArchive,
            '"$name" holds an archive.',
          );
        }
      }

      Future<void> emit(Uint8List bytes) async {
        if (bytes.isEmpty) return;
        if (written + bytes.length > entry.uncompressedSize) {
          throw _Refusal(
            EpubArchiveProblem.largerThanDeclared,
            '"$name" is larger than it declares.',
          );
        }
        if (_bytesWritten + bytes.length > _limits.maxTotalBytes) {
          throw _Refusal(
            EpubArchiveProblem.expansionTooLarge,
            'The archive expands to more than ${_limits.maxTotalBytes} bytes.',
          );
        }
        if (!headChecked) {
          head.add(Uint8List.sublistView(bytes, 0, math.min(8, bytes.length)));
          if (head.length >= 8) checkHead();
        }
        crc = zipCrc32Update(crc, bytes);
        written += bytes.length;
        _bytesWritten += bytes.length;
        await _write(() => writer.write(bytes, bytes.length));
      }

      Uint8List inflate(ZipInflater inflater, Uint8List? slice) {
        try {
          return slice == null ? inflater.finish() : inflater.add(slice);
        } on Object {
          throw _Refusal(
            EpubArchiveProblem.corrupt,
            '"$name" has corrupt compressed data.',
          );
        }
      }

      final buffer = Uint8List(zipReadChunkSize);
      await reader.setPosition(range.start);
      var remaining = range.end - range.start;
      while (remaining > 0) {
        final want = math.min(remaining, buffer.length);
        var got = 0;
        while (got < want) {
          final view = Uint8List.sublistView(buffer, got, want);
          final n = await reader.readInto(view, view.length);
          if (n <= 0) {
            throw _Refusal(EpubArchiveProblem.corrupt, '"$name" is cut off.');
          }
          got += n;
        }
        remaining -= want;
        if (inflater == null) {
          await emit(Uint8List.sublistView(buffer, 0, want));
        } else {
          for (var s = 0; s < want; s += zipInflateSliceSize) {
            final slice = Uint8List.sublistView(
              buffer,
              s,
              math.min(want, s + zipInflateSliceSize),
            );
            await emit(inflate(inflater, slice));
          }
        }
      }
      if (inflater != null) await emit(inflate(inflater, null));
      if (!headChecked) checkHead();
      if (written != entry.uncompressedSize || crc != entry.crc32) {
        throw _Refusal(
          EpubArchiveProblem.checksumMismatch,
          '"$name" does not match its checksum.',
        );
      }
      await _write(writer.flush);
      return StagedEpubFile(
        name: planned.segments.join('/'),
        path: target,
        sizeBytes: written,
      );
    } finally {
      try {
        await writer.close();
      } on Object {
        // The staged file is removed with the rest on a refusal.
      }
    }
  }

  /// The staged path of [segments]: the staging root joined with the
  /// validated segments, checked again to lie inside staging.
  String _target(List<String> segments) {
    for (final s in segments) {
      if (s.isEmpty ||
          s == '.' ||
          s == '..' ||
          s.contains('/') ||
          s.contains(r'\') ||
          s.contains('\u0000')) {
        throw const _Refusal(
          EpubArchiveProblem.unsafeName,
          'A name escapes the staging directory.',
        );
      }
    }
    final target = '$_staging/${segments.join('/')}';
    final rest = target.substring(_staging.length + 1).split('/');
    if (!target.startsWith('$_staging/') ||
        rest.length != segments.length ||
        rest.any((s) => s.isEmpty || s == '.' || s == '..')) {
      throw const _Refusal(
        EpubArchiveProblem.unsafeName,
        'A name escapes the staging directory.',
      );
    }
    return target;
  }

  Future<T> _write<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on ImportIoException catch (e) {
      throw _WriteFailed(e);
    }
  }

  /// Removes everything staged and returns the refusal.
  Future<EpubArchiveResult> refuse(
    EpubArchiveProblem problem,
    String detail,
  ) async {
    if (_wroteAnything) await _clearStaging();
    return EpubArchiveRefused(problem, detail, bytesWritten: _bytesWritten);
  }

  Future<void> _clearStaging() async {
    try {
      for (final child in await _fs.list(_staging)) {
        if (child.isEmpty || child == '.' || child == '..') continue;
        if (child.contains('/') || child.contains(r'\')) continue;
        await _fs.delete('$_staging/$child');
      }
    } on Object {
      // Best effort: the ingest pipeline deletes its staging directory on
      // any failure as well (design D2).
    }
  }

  Future<void> close() async {
    try {
      await _reader?.close();
    } on Object {
      // Closing a reader that failed is best effort.
    }
  }
}

/// Whether the decoded name encodes back to exactly the stored bytes. The
/// UTF-8 decoder drops a leading byte-order mark, so `\uFEFFOEBPS/x.xhtml`
/// would otherwise be read as `OEBPS/x.xhtml` while other readers see
/// another name.
bool _roundTrips(ZipCentralEntry entry) {
  final name = entry.name;
  if (name == null) return false;
  final bytes = utf8.encode(name);
  final raw = entry.rawName;
  if (bytes.length != raw.length) return false;
  for (var i = 0; i < raw.length; i++) {
    if (bytes[i] != raw[i]) return false;
  }
  return true;
}

/// Further name rules on top of the shared zip reader's: no whitespace
/// other than a space, no segment ending in a dot or a space (Windows drops
/// them), and no character a normalising file system could merge with
/// another (combining marks, conjoining Hangul jamo, canonical singletons)
/// or that hides or reorders text.
bool _strictName(List<String> segments) {
  for (final s in segments) {
    if (s.endsWith('.') || s.endsWith(' ')) return false;
    if (_marks.hasMatch(s)) return false;
    for (final r in s.runes) {
      if (_suspicious(r)) return false;
    }
  }
  return true;
}

final _marks = RegExp(r'\p{M}', unicode: true);

bool _suspicious(int r) {
  if (r < 0x80) return false;
  return r == 0x00A0 || // no-break space
      r == 0x00AD || // soft hyphen
      r == 0x034F || // combining grapheme joiner
      r == 0x061C || // Arabic letter mark
      r == 0x0374 ||
      r == 0x037E ||
      r == 0x0387 ||
      r == 0x1680 ||
      (r >= 0x1100 && r <= 0x11FF) || // conjoining Hangul jamo
      (r >= 0xA960 && r <= 0xA97F) ||
      (r >= 0xD7B0 && r <= 0xD7FF) ||
      r == 0x115F ||
      r == 0x1160 ||
      r == 0x17B4 ||
      r == 0x17B5 ||
      (r >= 0x180B && r <= 0x180F) ||
      _greekSingletons.contains(r) ||
      (r >= 0x2000 && r <= 0x200F) || // spaces, zero width, marks
      (r >= 0x2028 && r <= 0x202F) || // separators, bidi embeddings
      (r >= 0x205F && r <= 0x206F) || // invisible operators, bidi isolates
      r == 0x2126 ||
      r == 0x212A ||
      r == 0x212B ||
      r == 0x2329 ||
      r == 0x232A ||
      r == 0x3000 ||
      r == 0x3164 ||
      (r >= 0xF900 && r <= 0xFAFF) || // CJK compatibility ideographs
      (r >= 0xFE00 && r <= 0xFE0F) || // variation selectors
      r == 0xFEFF ||
      r == 0xFFA0 ||
      (r >= 0xFFF0 && r <= 0xFFFF) ||
      (r >= 0x2F800 && r <= 0x2FA1F) ||
      (r >= 0xE0000 && r <= 0xE0FFF); // tags, variation selectors
}

/// Greek letters with oxia that decompose to a single tonos letter.
const _greekSingletons = {
  0x1F71,
  0x1F73,
  0x1F75,
  0x1F77,
  0x1F79,
  0x1F7B,
  0x1F7D,
  0x1FBB,
  0x1FBE,
  0x1FC9,
  0x1FCB,
  0x1FD3,
  0x1FDB,
  0x1FE3,
  0x1FEB,
  0x1FEE,
  0x1FEF,
  0x1FF9,
  0x1FFB,
  0x1FFD,
};

/// Case- and accent-insensitive key of a segment (upper-casing first folds
/// `ß` and the long s the way case-insensitive file systems do).
String _key(String segment) => normalizeTitle(segment.toUpperCase());

String _extension(String base) {
  final dot = base.lastIndexOf('.');
  return dot < 0 ? '' : base.substring(dot + 1).toLowerCase();
}

bool _allowed(List<String> segments) {
  final path = segments.join('/');
  if (path == 'mimetype') return true;
  if (segments.first == 'META-INF') return epubMetaInfFiles.contains(path);
  if (segments.any((s) => s.startsWith('.') || s.toLowerCase() == '__macosx')) {
    return false;
  }
  return epubContentExtensions.contains(_extension(segments.last));
}

/// Zip (local header, end record, spanning marker), gzip, 7z, RAR, xz and
/// Zstandard signatures.
bool _isArchiveSignature(Uint8List b) {
  bool starts(List<int> sig) {
    if (b.length < sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (b[i] != sig[i]) return false;
    }
    return true;
  }

  return starts(const [0x50, 0x4B, 0x03, 0x04]) ||
      starts(const [0x50, 0x4B, 0x05, 0x06]) ||
      starts(const [0x50, 0x4B, 0x07, 0x08]) ||
      starts(const [0x1F, 0x8B]) ||
      starts(const [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]) ||
      starts(ascii.encode('Rar!')) ||
      starts(const [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]) ||
      starts(const [0x28, 0xB5, 0x2F, 0xFD]);
}
