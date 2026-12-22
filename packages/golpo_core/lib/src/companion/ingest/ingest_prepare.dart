/// The worker half of the companion text ingest pipeline (add-companion-texts
/// design D2): copy into staging, sniff, validate, convert. It runs in a
/// worker isolate in the app ([IsolateTextIngestWorker] in
/// `package:golpo_core/library_import_io.dart`) and in the calling isolate in
/// tests ([InProcessTextIngestWorker]); both run [runTextPrepareJob].
///
/// The worker writes only inside the job's staging directory and never
/// commits anything; [TextIngestPipeline] checks free space before it and
/// commits or deletes the staging directory after it.
library;

import 'dart:async';

import '../../../library/import/chunked_copy.dart';
import '../../../library/import/content_hash.dart';
import '../../../library/import/import_cancel_token.dart';
import '../../../library/import/import_file_system.dart';
import '../../../library/import/zip_import.dart' show ZipInflaterFactory;
import '../../plugins/contracts/text_item.dart' show TextFormat;
import '../mobi/mobi_container.dart' show checkMobiSupported;
import '../mobi/mobi_result.dart' show MobiFailure;
import 'decode_text.dart';
import 'drm_check.dart';
import 'epub_archive_guard.dart';
import 'limits.dart';
import 'sniff.dart';
import 'text_converter.dart';

/// The stages of one ingest, in order.
enum TextIngestStage {
  /// Size and free-space checks; nothing is written yet.
  checkingSpace,

  /// Copying (or taking a download) into staging.
  copying,

  /// Deciding the format from the staged bytes.
  sniffing,

  /// Archive guard, DRM check and text decoding.
  validating,

  /// The [TextConverter] builds the chapter cache.
  converting,

  /// Moving the files to `Texts/<text id>/` and the caller's row commit;
  /// not cancellable.
  committing,
}

/// A bytes source for an ingest: a picked file, a finished download, or any
/// other port that can be read in chunks.
///
/// With [IsolateTextIngestWorker] the source is sent to the worker isolate,
/// so it must hold only sendable state (paths and plain values, not open
/// files or streams); it opens its reader there.
abstract interface class TextIngestSource {
  /// The name the user knows the file by (`Dracula.epub`); a hint only, the
  /// format is decided by content.
  String get displayName;

  /// Length in bytes, known before anything is copied (checked against the
  /// 100 MB limit and the free space first).
  int get sizeBytes;

  /// Opens a reader over the bytes from the start, on the worker's
  /// [fileSystem]. Closed by the worker.
  Future<ChunkReader> open(ImportFileSystem fileSystem);
}

/// A file on the device, or a download's finished file, read by path. The
/// original is only read; it is never moved or changed.
final class TextFileSource implements TextIngestSource {
  const TextFileSource({
    required this.path,
    required this.sizeBytes,
    required this.displayName,
  });

  /// The file at [path] on [fileSystem]; null when nothing readable is
  /// there.
  static Future<TextFileSource?> stat(
    ImportFileSystem fileSystem,
    String path,
  ) async {
    final info = await fileSystem.stat(path);
    if (info == null || !info.isFile) return null;
    final slash = path.lastIndexOf(RegExp(r'[/\\]'));
    return TextFileSource(
      path: path,
      sizeBytes: info.sizeBytes,
      displayName: path.substring(slash + 1),
    );
  }

  /// Absolute path of the file.
  final String path;

  @override
  final int sizeBytes;

  @override
  final String displayName;

  @override
  Future<ChunkReader> open(ImportFileSystem fileSystem) =>
      fileSystem.openRead(path);
}

/// One progress report. [bytesDone] and [bytesTotal] are set while copying,
/// [fraction] while converting when the converter reports it.
final class TextIngestProgress {
  const TextIngestProgress(
    this.stage, {
    this.bytesDone,
    this.bytesTotal,
    this.fraction,
  });

  final TextIngestStage stage;
  final int? bytesDone;
  final int? bytesTotal;
  final double? fraction;

  @override
  String toString() =>
      'TextIngestProgress(${stage.name}'
      '${bytesDone == null ? '' : ' $bytesDone/$bytesTotal'}'
      '${fraction == null ? '' : ' $fraction'})';
}

/// Names inside one ingest's staging directory.
abstract final class TextStagingLayout {
  /// The copy of the source before its format is known.
  static const incoming = 'incoming.part';

  /// The tree that becomes `Texts/<text id>/`.
  static const text = 'text';

  /// Inside [text]: the per-chapter cache directory (design D7).
  static const chapters = 'chapters';

  /// Scratch space for intermediate files (the extracted EPUB); never
  /// committed.
  static const work = 'work';

  /// The stored original's name for [format] (design D1:
  /// `original.<ext>`).
  static String originalName(TextFormat format) =>
      'original.${format.wireName}';
}

/// What the worker is asked to do.
final class TextPrepareJob {
  const TextPrepareJob({
    required this.source,
    required this.stagingDirectory,
    this.parseTimeout = CompanionTextLimits.parseTimeout,
    this.chunkSize = defaultCopyChunkSize,
    this.progressInterval = defaultProgressInterval,
  });

  final TextIngestSource source;

  /// Absolute path of a directory that does not exist yet; the worker
  /// creates it and writes nothing outside it.
  final String stagingDirectory;

  /// Wall-clock budget of validation plus conversion (design D3).
  final Duration parseTimeout;

  /// Copy chunk size.
  final int chunkSize;

  /// Minimum time between two copy progress reports.
  final Duration progressInterval;
}

/// What the worker ended with. Except for [TextPrepared] the staging
/// directory holds nothing the pipeline keeps; it deletes it either way.
sealed class TextPrepareResult {
  const TextPrepareResult();
}

/// Staging holds `text/original.<ext>` and `text/chapters/`, ready to commit.
final class TextPrepared extends TextPrepareResult {
  const TextPrepared({
    required this.format,
    required this.sizeBytes,
    required this.sha256,
    required this.conversion,
  });

  /// The detected format.
  final TextFormat format;

  /// Size of the stored original.
  final int sizeBytes;

  /// SHA-256 of the stored original, lower-case hex.
  final String sha256;

  /// What the converter reported.
  final TextConverted conversion;
}

/// The file was refused at [stage] for [reason].
final class TextPrepareRefused extends TextPrepareResult {
  const TextPrepareRefused(this.stage, this.reason, [this.detail = '']);

  final TextIngestStage stage;
  final TextRefusal reason;
  final String detail;
}

/// Cancelled at [stage].
final class TextPrepareCancelled extends TextPrepareResult {
  const TextPrepareCancelled(this.stage);

  final TextIngestStage stage;
}

/// A storage or worker failure at [stage]; [storageFull] when the device ran
/// out of space.
final class TextPrepareFailed extends TextPrepareResult {
  const TextPrepareFailed(this.stage, this.detail, {this.storageFull = false});

  final TextIngestStage stage;
  final String detail;
  final bool storageFull;
}

/// Runs the worker stages somewhere: in this isolate or a worker isolate.
abstract interface class TextIngestWorker {
  /// Runs [job], stopping soon after [cancelToken] is cancelled. Never
  /// throws: problems come back as a [TextPrepareResult].
  Future<TextPrepareResult> prepare(
    TextPrepareJob job, {
    required ImportCancelToken cancelToken,
    void Function(TextIngestProgress progress)? onProgress,
  });
}

/// Runs [runTextPrepareJob] in the calling isolate, for tests and file
/// systems that cannot cross isolates. The app uses the isolate worker.
final class InProcessTextIngestWorker implements TextIngestWorker {
  const InProcessTextIngestWorker({
    required this.fileSystem,
    required this.inflater,
    required this.converter,
  });

  final ImportFileSystem fileSystem;
  final ZipInflaterFactory inflater;
  final TextConverter converter;

  @override
  Future<TextPrepareResult> prepare(
    TextPrepareJob job, {
    required ImportCancelToken cancelToken,
    void Function(TextIngestProgress progress)? onProgress,
  }) => runTextPrepareJob(
    job,
    fileSystem: fileSystem,
    inflater: inflater,
    converter: converter,
    isCancelled: () => cancelToken.isCancelled,
    onProgress: onProgress,
  );
}

/// The worker stages, shared by every [TextIngestWorker]: create the staging
/// directory, copy the source into it in chunks, sniff the staged bytes,
/// validate them (EPUB: archive guard then DRM check; MOBI: DRM check; TXT:
/// decoding), hash the original and call [converter]. [isCancelled] is
/// checked between stages, at every copy chunk and by the converter. Never
/// throws.
Future<TextPrepareResult> runTextPrepareJob(
  TextPrepareJob job, {
  required ImportFileSystem fileSystem,
  required ZipInflaterFactory inflater,
  required TextConverter converter,
  required bool Function() isCancelled,
  void Function(TextIngestProgress progress)? onProgress,
}) async {
  final run = _PrepareRun(
    job,
    fileSystem,
    inflater,
    converter,
    isCancelled,
    onProgress,
  );
  try {
    return await run.execute();
  } on _Stop catch (stop) {
    return stop.result;
  } on ImportIoException catch (e) {
    return TextPrepareFailed(
      run.stage,
      e.message,
      storageFull: e.kind == ImportIoErrorKind.storageFull,
    );
  } on Object catch (e) {
    return TextPrepareFailed(run.stage, '$e');
  }
}

/// A converter's own reports stop here; 1 is reported by the worker once the
/// conversion succeeded.
const _maxConverterFraction = 0.99;

final class _Stop implements Exception {
  const _Stop(this.result);
  final TextPrepareResult result;
}

final class _PrepareRun {
  _PrepareRun(
    this.job,
    this.fs,
    this.inflater,
    this.converter,
    this._isCancelled,
    this.onProgress,
  );

  final TextPrepareJob job;
  final ImportFileSystem fs;
  final ZipInflaterFactory inflater;
  final TextConverter converter;
  final bool Function() _isCancelled;
  final void Function(TextIngestProgress progress)? onProgress;

  var stage = TextIngestStage.copying;
  var _timedOut = false;

  /// The highest converting fraction reported: progress never goes back.
  var _fraction = 0.0;

  String get _root => job.stagingDirectory;
  bool _cancelled() => _isCancelled() || _timedOut;

  void _checkCancel() {
    if (_isCancelled()) throw _Stop(TextPrepareCancelled(stage));
  }

  Never _refuse(TextRefusal reason, [String detail = '']) =>
      throw _Stop(TextPrepareRefused(stage, reason, detail));

  void _enter(TextIngestStage next) {
    stage = next;
    _checkCancel();
    onProgress?.call(TextIngestProgress(next));
  }

  Future<TextPrepareResult> execute() async {
    _enter(TextIngestStage.copying);
    final source = job.source;
    final size = source.sizeBytes;
    if (size > CompanionTextLimits.maxFileBytes) {
      _refuse(TextRefusal.tooLarge);
    }
    if (size <= 0) _refuse(TextRefusal.empty);
    await fs.createDirectory(_root, recursive: true);
    final incoming = '$_root/${TextStagingLayout.incoming}';
    await _copy(source, incoming, size);

    _enter(TextIngestStage.sniffing);
    final sniffed = await sniffTextFormat(fs, incoming);
    final format = switch (sniffed) {
      TextSniffed(:final format) => format,
      TextSniffRefused(:final reason) => _refuse(reason),
    };
    final textDir = '$_root/${TextStagingLayout.text}';
    final cacheDir = '$textDir/${TextStagingLayout.chapters}';
    await fs.createDirectory(cacheDir, recursive: true);
    final original = '$textDir/${TextStagingLayout.originalName(format)}';
    await fs.rename(incoming, original);

    _enter(TextIngestStage.validating);
    final watch = Stopwatch()..start();
    EpubArchiveStaged? epub;
    TextDecoded? text;
    switch (format) {
      case TextFormat.epub:
        final guarded =
            await EpubArchiveGuard(fileSystem: fs, inflater: inflater).extract(
              archivePath: original,
              stagingDirectory: '$_root/${TextStagingLayout.work}/epub',
            );
        epub = switch (guarded) {
          EpubArchiveStaged() => guarded,
          // Writing into staging failed: a storage problem, not the book's.
          EpubArchiveRefused(
            problem: EpubArchiveProblem.writeFailed,
            :final detail,
          ) =>
            throw _Stop(TextPrepareFailed(stage, detail)),
          EpubArchiveRefused(:final reason, :final detail) => _refuse(
            reason,
            detail,
          ),
        };
        _drm(await checkStagedEpubDrm(fs, epub));
      case TextFormat.mobi:
        _drm(await checkMobiDrm(fs, original));
        // Link-time refusal of a compression or encoding the MOBI reader
        // cannot decode (task 2.7, spec scenario "Undecodable MOBI").
        if (await checkMobiSupported(fs, original)
            case final MobiFailure<void> refused) {
          _refuse(refused.reason, refused.detail);
        }
      case TextFormat.txt:
        text = switch (await decodeTextFile(fs, original)) {
          final TextDecoded decoded => decoded,
          TextDecodeRefused(:final reason) => _refuse(reason),
        };
    }
    _checkCancel();
    final digest = await fullContentHash(fs, original, size);
    final sha256 = digest.substring(digest.lastIndexOf(':') + 1);

    _enter(TextIngestStage.converting);
    final left = job.parseTimeout - watch.elapsed;
    final conversion = await _convert(
      TextConversionRequest(
        format: format,
        originalPath: original,
        cacheDirectory: cacheDir,
        epub: epub,
        text: text,
      ),
      left.isNegative ? Duration.zero : left,
    );
    _checkCancel();
    // The extracted EPUB is only the converter's input; drop it now so the
    // staging directory holds just what is committed.
    await fs.delete('$_root/${TextStagingLayout.work}');
    return TextPrepared(
      format: format,
      sizeBytes: size,
      sha256: sha256,
      conversion: conversion,
    );
  }

  void _drm(DrmCheckResult result) {
    if (result case DrmRejected(:final reason, :final detail)) {
      _refuse(reason, detail);
    }
  }

  Future<void> _copy(TextIngestSource source, String to, int size) async {
    final watch = Stopwatch()..start();
    var last = Duration.zero;
    ChunkReader? reader;
    ChunkWriter? writer;
    try {
      reader = await source.open(fs);
      writer = await fs.createWrite(to);
      onProgress?.call(
        TextIngestProgress(stage, bytesDone: 0, bytesTotal: size),
      );
      final CopyStats? stats;
      try {
        stats = await copyInChunks(
          reader: reader,
          writer: writer,
          expectedBytes: size,
          chunkSize: job.chunkSize,
          isCancelled: _isCancelled,
          onChunk: (bytes) {
            final now = watch.elapsed;
            if (bytes == size || now - last >= job.progressInterval) {
              last = now;
              onProgress?.call(
                TextIngestProgress(stage, bytesDone: bytes, bytesTotal: size),
              );
            }
          },
        );
      } on ChunkCopyError catch (e) {
        if (e.duringRead) _refuse(TextRefusal.unreadable, e.error.message);
        throw e.error;
      }
      if (stats == null) throw _Stop(TextPrepareCancelled(stage));
      await writer.flush();
    } on ImportIoException catch (e) {
      // Opening the source failed: the file is gone or unreadable.
      if (reader == null) _refuse(TextRefusal.unreadable, e.message);
      rethrow;
    } finally {
      await _quietly(() async => writer?.close());
      await _quietly(() async => reader?.close());
    }
  }

  Future<TextConverted> _convert(
    TextConversionRequest request,
    Duration budget,
  ) async {
    final TextConversionResult result;
    try {
      result = await converter
          .convert(
            request,
            fileSystem: fs,
            isCancelled: _cancelled,
            onProgress: (fraction) {
              if (_cancelled()) return;
              // Monotonic, and 1 only once the conversion succeeded.
              final next = fraction.isNaN
                  ? _fraction
                  : fraction.clamp(_fraction, _maxConverterFraction);
              if (next == _fraction && _fraction > 0) return;
              _fraction = next;
              onProgress?.call(TextIngestProgress(stage, fraction: next));
            },
          )
          .timeout(budget);
    } on TimeoutException {
      // Tell the converter to stop; whatever it still writes is inside
      // staging, which the pipeline deletes.
      _timedOut = true;
      _checkCancel();
      _refuse(TextRefusal.corrupt, 'conversion took longer than $budget');
    } on ImportIoException {
      _checkCancel();
      rethrow;
    } on Object catch (e) {
      _checkCancel();
      // A converter failing on hostile or broken markup fails only this
      // book (design D15).
      _refuse(TextRefusal.corrupt, '$e');
    }
    _checkCancel();
    final converted = switch (result) {
      TextConversionRefused(:final reason, :final detail) => _refuse(
        reason,
        detail,
      ),
      TextConverted(chapterCount: <= 0) => _refuse(
        TextRefusal.corrupt,
        'no readable chapters',
      ),
      final TextConverted converted => converted,
    };
    onProgress?.call(
      const TextIngestProgress(TextIngestStage.converting, fraction: 1),
    );
    return converted;
  }
}

Future<void> _quietly(Future<void> Function() action) async {
  try {
    await action();
  } on Object {
    // Best-effort cleanup; the pipeline deletes the staging directory.
  }
}
