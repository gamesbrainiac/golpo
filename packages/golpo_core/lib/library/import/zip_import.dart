/// Zip archive import (add-library design decision 6 and L9): the archive is
/// read through a [ChunkReader] (a path, or the picked document's
/// descriptor), its audio streamed into a staging folder in Golpo's storage,
/// and that folder imported like any folder of copied files.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../backup/zip_stream_writer.dart' show zipCrc32Update;
import '../drift_library_repository.dart' show IdGenerator, generateUuidV4;
import '../library_repository.dart';
import '../relative_path.dart';
import '../storage_root.dart';
import 'chunked_copy.dart';
import 'directory_lister.dart';
import 'folder_import.dart';
import 'folder_plan.dart';
import 'import_batch.dart';
import 'import_cancel_token.dart';
import 'import_duplicates.dart';
import 'import_file_system.dart';
import 'import_pipeline.dart';
import 'import_rejection.dart';
import 'import_summary.dart';
import 'zip_archive.dart';

/// Raw deflate, fed in slices. The `dart:io` implementation is
/// `IoZipInflater` in `package:golpo_core/library_import_io.dart`.
abstract interface class ZipInflater {
  /// Inflates [chunk] and returns the bytes it produced (possibly none).
  /// Throws on corrupt data.
  Uint8List add(Uint8List chunk);

  /// Ends the stream and returns the remaining bytes. Throws on corrupt
  /// data.
  Uint8List finish();
}

/// Creates a fresh [ZipInflater] per entry.
typedef ZipInflaterFactory = ZipInflater Function();

/// Answers the free bytes on the volume of the storage root, or null when
/// unknown.
typedef FreeSpaceProbe = Future<int?> Function();

/// Where zip imports stage their files.
abstract final class ZipImportLayout {
  /// Directory under the storage root holding one folder per running zip
  /// import. On the same volume as `Books/`, so staged files are moved into
  /// their book, not copied a second time.
  static const stagingDirectory = '.golpo-zip-staging';
}

/// Bytes read from the archive per read call.
const zipReadChunkSize = 64 * 1024;

/// Compressed bytes handed to the inflater at once. Deflate expands at most
/// 1032 times, so one slice inflates to at most about 8.3 MB however the
/// archive lies about its sizes; nothing larger is ever held in memory.
const zipInflateSliceSize = 8 * 1024;

/// A zip archive to import.
final class ZipSource {
  const ZipSource({
    required this.displayName,
    required this.sizeBytes,
    required this.open,
  });

  /// The archive at [path] on [fileSystem]; null when nothing is there.
  static Future<ZipSource?> file(
    ImportFileSystem fileSystem,
    String path,
  ) async {
    final info = await fileSystem.stat(path);
    if (info == null || !info.isFile) return null;
    final slash = path.lastIndexOf(RegExp(r'[/\\]'));
    return ZipSource(
      displayName: path.substring(slash + 1),
      sizeBytes: info.sizeBytes,
      open: () => fileSystem.openRead(path),
    );
  }

  /// The archive's file name as the user knows it (`Book.zip`).
  final String displayName;

  /// Its length in bytes.
  final int sizeBytes;

  /// Opens a seekable reader over the archive; closed by the importer.
  final Future<ChunkReader> Function() open;
}

/// The free space a zip import needs and does not have.
final class ZipSpaceShortfall {
  const ZipSpaceShortfall({
    required this.requiredBytes,
    required this.freeBytes,
  });

  /// What the extracted files take.
  final int requiredBytes;

  /// What the device has free.
  final int freeBytes;

  /// How much more space is needed.
  int get missingBytes => requiredBytes - freeBytes;

  /// "1 GB more space is needed", for the summary.
  String get message =>
      '${formatStorageSize(missingBytes)} more space is needed';
}

/// [bytes] in decimal units as the platform storage settings show them
/// ("1 GB", "1.5 GB", "300 MB", "12 KB").
String formatStorageSize(int bytes) {
  String one(double v, String unit) {
    final rounded = (v * 10).ceil() / 10;
    final text = rounded == rounded.roundToDouble()
        ? rounded.toStringAsFixed(0)
        : rounded.toStringAsFixed(1);
    return '$text $unit';
  }

  if (bytes >= 1000000000) return one(bytes / 1000000000, 'GB');
  if (bytes >= 1000000) return one(bytes / 1000000, 'MB');
  return one(math.max(bytes, 1) / 1000, 'KB');
}

/// What [ZipImporter.importZip] did.
final class ZipImportResult {
  const ZipImportResult({
    required this.archiveName,
    required this.summary,
    this.skippedEntries = const [],
    this.ignoredEntries = const [],
    this.spaceShortfall,
    this.extractionStarted = false,
    this.folder,
    this.archiveError,
  });

  /// The archive's display name.
  final String archiveName;

  /// Books imported, files rejected and the rest, as for any import. An
  /// archive that cannot be imported at all is one rejected entry named
  /// after the archive ([RejectionReason.unreadableArchive],
  /// [RejectionReason.archiveTooLarge], [RejectionReason.storageFull],
  /// [RejectionReason.noAudioFound] and so on).
  final ImportSummary summary;

  /// Entries left out for safety; the rest was imported.
  final List<SkippedZipEntry> skippedEntries;

  /// Entries left out because they are not audio or a cover image.
  final List<String> ignoredEntries;

  /// Set when the free space was too small; nothing was extracted.
  final ZipSpaceShortfall? spaceShortfall;

  /// Whether any byte was extracted.
  final bool extractionStarted;

  /// The import of the extracted folder, when it ran.
  final FolderImportResult? folder;

  /// Why the archive could not be read, when it could not.
  final ZipArchiveException? archiveError;

  /// "1 entry was skipped", or null when none was.
  String? get skippedNote {
    final n = skippedEntries.length;
    if (n == 0) return null;
    return n == 1 ? '1 entry was skipped' : '$n entries were skipped';
  }
}

/// Imports zip archives: reads the central directory, skips unsafe entries,
/// checks the limits and the free space before writing anything, streams
/// the audio (and cover images) into a staging folder under the storage
/// root, and imports that folder with [FolderImporter], so an archive of
/// loose files becomes one book and one of several top-level folders a
/// library folder of books (spec "Import zip archives").
///
/// The pipeline is built by [pipelineFor] around a [StagingMoveCopyEngine],
/// so each staged file is renamed into its book instead of copied again:
/// the import needs the extracted size once, which is what the free-space
/// check asks for.
///
/// On every failure, on cancel and after the import, the staging folder is
/// deleted, so no extracted file outlives the import; books copied are
/// "copied" books (design L9) whose files Golpo owns.
final class ZipImporter {
  ZipImporter({
    required ImportPipeline Function(CopyEngine copyEngine) pipelineFor,
    required CopyEngine copyEngine,
    required LibraryRepository repository,
    required ImportFileSystem fileSystem,
    required this._lister,
    required StorageRoot storageRoot,
    required this._inflater,
    this.freeSpaceBytes,
    this.limits = const ZipImportLimits(),
    this.folderLimits = const FolderImportLimits(),
    IdGenerator? idGenerator,
  }) : _repo = repository,
       _fs = fileSystem,
       _resolver = StorageResolver(storageRoot),
       _newId = idGenerator ?? generateUuidV4 {
    _pipeline = pipelineFor(
      StagingMoveCopyEngine(
        fileSystem: fileSystem,
        fallback: copyEngine,
        stagingDirectory: () => _stagingRoot,
      ),
    );
  }

  late final ImportPipeline _pipeline;
  final LibraryRepository _repo;
  final ImportFileSystem _fs;
  final DirectoryLister _lister;
  final StorageResolver _resolver;
  final ZipInflaterFactory _inflater;
  final IdGenerator _newId;

  /// Free bytes on the storage volume; without it (or when it answers null)
  /// the import proceeds and a full disk fails the write, which cleans up.
  final FreeSpaceProbe? freeSpaceBytes;

  /// Bounds on the archive.
  final ZipImportLimits limits;

  /// Bounds on the extracted folder.
  final FolderImportLimits folderLimits;

  String get _stagingRoot =>
      _resolver.resolve(RelativePath.parse(ZipImportLayout.stagingDirectory));

  /// Deletes what crashed zip imports left in the staging directory. Call
  /// once on start, before any zip import runs.
  Future<void> cleanUpStaleStaging() => _fs.delete(_stagingRoot);

  /// Imports the archive at [path].
  Future<ZipImportResult> importZipFile(
    String path, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(int bytesDone, int bytesTotal)? onExtractProgress,
    void Function(ImportBatchProgress progress)? onProgress,
    DuplicateResolver? duplicateResolver,
  }) async {
    final slash = path.lastIndexOf(RegExp(r'[/\\]'));
    final name = path.substring(slash + 1);
    ZipSource? source;
    try {
      source = await ZipSource.file(_fs, path);
    } on ImportIoException {
      return _rejected(name, RejectionReason.unreadableSource);
    }
    if (source == null) return _rejected(name, RejectionReason.fileMissing);
    return importZip(
      source,
      parentId: parentId,
      cancelToken: cancelToken,
      onExtractProgress: onExtractProgress,
      onProgress: onProgress,
      duplicateResolver: duplicateResolver,
    );
  }

  /// Imports [source] into [parentId] (the library root when null).
  Future<ZipImportResult> importZip(
    ZipSource source, {
    String? parentId,
    ImportCancelToken? cancelToken,
    void Function(int bytesDone, int bytesTotal)? onExtractProgress,
    void Function(ImportBatchProgress progress)? onProgress,
    DuplicateResolver? duplicateResolver,
  }) async {
    final token = cancelToken ?? ImportCancelToken();
    final name = source.displayName;
    final ChunkReader reader;
    try {
      reader = await source.open();
    } on ImportIoException catch (e) {
      return _rejected(
        name,
        e.kind == ImportIoErrorKind.notFound
            ? RejectionReason.fileMissing
            : RejectionReason.unreadableSource,
      );
    }
    String? stage;
    var started = false;
    ZipExtractionPlan? plan;
    try {
      final directory = await readZipDirectory(
        reader,
        source.sizeBytes,
        limits: limits,
      );
      plan = planZipExtraction(directory.entries, limits: limits);
      if (!plan.hasAudio) {
        return _rejected(name, RejectionReason.noAudioFound, plan: plan);
      }
      final ranges = await _locate(reader, plan, directory);
      final required = plan.totalBytes;
      final free = await _freeSpace();
      if (free != null && free < required) {
        return _rejected(
          name,
          RejectionReason.storageFull,
          plan: plan,
          shortfall: ZipSpaceShortfall(
            requiredBytes: required,
            freeBytes: free,
          ),
        );
      }
      if (token.isCancelled) return _cancelled(name, plan, started: false);

      stage = '$_stagingRoot/${_newId()}';
      final root = '$stage/${_folderName(plan.topFolder ?? name)}';
      await _write(() => _fs.createDirectory(root, recursive: true));
      started = true;
      var done = 0;
      for (var i = 0; i < plan.files.length; i++) {
        final file = plan.files[i];
        final complete = await _extract(
          reader,
          file,
          ranges[i],
          '$root/${file.segments.join('/')}',
          token,
          (bytes) => onExtractProgress?.call(done + bytes, required),
        );
        if (!complete) return _cancelled(name, plan, started: true);
        done += file.entry.uncompressedSize;
      }
      onExtractProgress?.call(done, required);
      await _closeQuietly(reader);

      final folder =
          await FolderImporter(
            pipeline: _pipeline,
            repository: _repo,
            lister: _lister,
            limits: folderLimits,
          ).importFolder(
            root,
            parentId: parentId,
            cancelToken: token,
            onProgress: onProgress,
            duplicateResolver: duplicateResolver,
          );
      return ZipImportResult(
        archiveName: name,
        summary: folder.summary,
        skippedEntries: plan.skipped,
        ignoredEntries: plan.ignored,
        extractionStarted: true,
        folder: folder,
      );
    } on ZipArchiveException catch (e) {
      return _rejected(
        name,
        e.kind == ZipArchiveErrorKind.tooLarge
            ? RejectionReason.archiveTooLarge
            : RejectionReason.unreadableArchive,
        plan: plan,
        started: started,
        error: e,
      );
    } on _WriteFailed catch (e) {
      return _rejected(
        name,
        e.error.kind == ImportIoErrorKind.storageFull
            ? RejectionReason.storageFull
            : RejectionReason.otherError,
        plan: plan,
        started: started,
      );
    } on ImportIoException catch (e) {
      // Reading the archive failed.
      return _rejected(
        name,
        e.kind == ImportIoErrorKind.notFound
            ? RejectionReason.fileMissing
            : RejectionReason.unreadableSource,
        plan: plan,
        started: started,
      );
    } finally {
      await _closeQuietly(reader);
      if (stage != null) await _removeStage(stage);
    }
  }

  Future<int?> _freeSpace() async {
    try {
      return await freeSpaceBytes?.call();
    } on Object {
      return null;
    }
  }

  /// Checks every extracted entry's local header and that no two entries'
  /// data overlap (overlapping entries are how some zip bombs multiply a
  /// small archive), before anything is written.
  Future<List<({int start, int end})>> _locate(
    ChunkReader reader,
    ZipExtractionPlan plan,
    ZipDirectory directory,
  ) async {
    final ranges = <({int start, int end})>[
      for (final f in plan.files)
        await locateZipData(reader, f.entry, directory.centralDirectoryOffset),
    ];
    final sorted = [...ranges]..sort((a, b) => a.start.compareTo(b.start));
    for (var i = 1; i < sorted.length; i++) {
      if (sorted[i].start < sorted[i - 1].end) {
        throw const ZipArchiveException(
          ZipArchiveErrorKind.corrupt,
          'Two entries share their data.',
        );
      }
    }
    return ranges;
  }

  /// Streams one entry to [target]: never more than one read chunk and one
  /// inflated slice in memory, never more bytes written than the entry
  /// declares, and the CRC and size checked at the end. Returns false when
  /// cancelled. The staging folder is deleted by the caller on any outcome.
  Future<bool> _extract(
    ChunkReader reader,
    PlannedZipFile file,
    ({int start, int end}) range,
    String target,
    ImportCancelToken token,
    void Function(int bytes) onBytes,
  ) async {
    final entry = file.entry;
    final name = entry.displayName;
    final slash = target.lastIndexOf('/');
    await _write(
      () => _fs.createDirectory(target.substring(0, slash), recursive: true),
    );
    final writer = await _write(() => _fs.createWrite(target));
    try {
      final inflater = entry.method == 8 ? _inflater() : null;
      var crc = 0;
      var written = 0;
      Future<void> emit(Uint8List bytes) async {
        if (bytes.isEmpty) return;
        if (written + bytes.length > entry.uncompressedSize) {
          throw ZipArchiveException(
            ZipArchiveErrorKind.corrupt,
            '"$name" is larger than it declares.',
          );
        }
        crc = zipCrc32Update(crc, bytes);
        written += bytes.length;
        await _write(() => writer.write(bytes, bytes.length));
      }

      Uint8List inflate(Uint8List Function() step) {
        try {
          return step();
        } on Object {
          throw ZipArchiveException(
            ZipArchiveErrorKind.corrupt,
            '"$name" has corrupt compressed data.',
          );
        }
      }

      final buffer = Uint8List(zipReadChunkSize);
      await reader.setPosition(range.start);
      var remaining = range.end - range.start;
      while (remaining > 0) {
        if (token.isCancelled) return false;
        final want = math.min(remaining, buffer.length);
        var got = 0;
        while (got < want) {
          final view = Uint8List.sublistView(buffer, got, want);
          final n = await reader.readInto(view, view.length);
          if (n == 0) {
            throw ZipArchiveException(
              ZipArchiveErrorKind.corrupt,
              '"$name" is cut off.',
            );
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
            await emit(inflate(() => inflater.add(slice)));
          }
        }
        onBytes(written);
      }
      if (inflater != null) await emit(inflate(inflater.finish));
      if (written != entry.uncompressedSize || crc != entry.crc32) {
        throw ZipArchiveException(
          ZipArchiveErrorKind.corrupt,
          '"$name" does not match its checksum.',
        );
      }
      await _write(writer.flush);
      return true;
    } finally {
      try {
        await writer.close();
      } on Object {
        // The staging folder is deleted anyway.
      }
    }
  }

  Future<T> _write<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on ImportIoException catch (e) {
      throw _WriteFailed(e);
    }
  }

  Future<void> _removeStage(String stage) async {
    try {
      await _fs.delete(stage);
      if ((await _fs.list(_stagingRoot)).isEmpty) {
        await _fs.delete(_stagingRoot);
      }
    } on Object {
      // Left for cleanUpStaleStaging on the next start.
    }
  }

  ZipImportResult _rejected(
    String name,
    RejectionReason reason, {
    ZipExtractionPlan? plan,
    ZipSpaceShortfall? shortfall,
    bool started = false,
    ZipArchiveException? error,
  }) => ZipImportResult(
    archiveName: name,
    summary: ImportSummary(
      rejected: [RejectedFile(fileName: name, reason: reason, requestIndex: 0)],
    ),
    skippedEntries: plan?.skipped ?? const [],
    ignoredEntries: plan?.ignored ?? const [],
    spaceShortfall: shortfall,
    extractionStarted: started,
    archiveError: error,
  );

  ZipImportResult _cancelled(
    String name,
    ZipExtractionPlan plan, {
    required bool started,
  }) => ZipImportResult(
    archiveName: name,
    summary: ImportSummary(notAttempted: [name], cancelled: true),
    skippedEntries: plan.skipped,
    ignoredEntries: plan.ignored,
    extractionStarted: started,
  );
}

Future<void> _closeQuietly(ChunkReader reader) async {
  try {
    await reader.close();
  } on Object {
    // Nothing to do.
  }
}

/// The extraction folder's name, which titles the book: [name] without a
/// `.zip` extension, reduced to a safe single segment.
String _folderName(String name) {
  var stem = name;
  if (stem.toLowerCase().endsWith('.zip')) {
    stem = stem.substring(0, stem.length - 4);
  }
  stem = stem.replaceAll(RegExp(r'[/\\:\x00-\x1F\x7F]'), '_').trim();
  if (stem.isEmpty || stem == '.' || stem == '..' || stem.startsWith('.')) {
    return 'Archive';
  }
  return stem.length > 200 ? stem.substring(0, 200) : stem;
}

final class _WriteFailed implements Exception {
  const _WriteFailed(this.error);
  final ImportIoException error;
}

/// A [CopyEngine] that moves files out of the zip staging directory instead
/// of copying them (same volume, so a rename), and hands every other job to
/// [fallback]. When the rename fails it copies after all.
final class StagingMoveCopyEngine implements CopyEngine {
  StagingMoveCopyEngine({
    required ImportFileSystem fileSystem,
    required this._fallback,
    required String Function() stagingDirectory,
  }) : _fs = fileSystem,
       _staging = stagingDirectory;

  final ImportFileSystem _fs;
  final CopyEngine _fallback;
  final String Function() _staging;

  @override
  Future<CopyResult> copy(
    CopyJob job, {
    required ImportCancelToken cancelToken,
    void Function(int bytesCopied)? onProgress,
  }) async {
    final staging = _staging();
    if (!job.source.startsWith('$staging/') ||
        job.source.split('/').contains('..')) {
      return _fallback.copy(
        job,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
    }
    if (cancelToken.isCancelled) return const CopyCancelled(0);
    final ImportEntryInfo? info;
    try {
      info = await _fs.stat(job.source);
    } on ImportIoException catch (e) {
      return CopyFailed(error: e, duringRead: true);
    }
    if (info == null || !info.isFile) {
      return CopyFailed(
        error: ImportIoException(
          ImportIoErrorKind.notFound,
          '${job.source} is gone.',
        ),
        duringRead: true,
      );
    }
    if (info.sizeBytes != job.expectedBytes) {
      return CopyFailed(
        error: ImportIoException(
          ImportIoErrorKind.other,
          '${job.source} changed size.',
        ),
        duringRead: true,
        sourceChanged: true,
      );
    }
    try {
      await _fs.rename(job.source, job.destination);
    } on ImportIoException {
      return _fallback.copy(
        job,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
    }
    onProgress?.call(job.expectedBytes);
    return CopyCompleted(
      CopyStats(bytes: job.expectedBytes, chunks: 0, bufferSize: 0),
    );
  }
}
