/// Memory-bounded chunked copy and the engines that run it.
library;

import 'dart:math';
import 'dart:typed_data';

import 'import_cancel_token.dart';
import 'import_file_system.dart';

/// Default copy chunk size: 1 MiB.
///
/// The design leaves the size open. 1 MiB keeps the per-import heap cost at
/// one 1 MiB buffer whatever the file size, while keeping the number of
/// awaits (and cancel checks) per gigabyte around a thousand.
const int defaultCopyChunkSize = 1024 * 1024;

/// Default minimum time between two byte-progress reports: 100 ms (at most
/// ten updates per second per import, enough for a smooth progress bar and
/// far below what floods a listener or the isolate port).
const Duration defaultProgressInterval = Duration(milliseconds: 100);

/// One file to copy: [source] to a new file [destination] (absolute paths).
final class CopyJob {
  const CopyJob({
    required this.source,
    required this.destination,
    required this.expectedBytes,
    this.chunkSize = defaultCopyChunkSize,
    this.progressInterval = defaultProgressInterval,
  }) : assert(chunkSize > 0, 'chunkSize must be positive');

  /// File to read.
  final String source;

  /// File to create; must not exist.
  final String destination;

  /// Size of [source] when it was validated. A shorter or longer source at
  /// copy time is reported as [CopyFailed.sourceChanged].
  final int expectedBytes;

  /// Size of the one buffer the copy uses.
  final int chunkSize;

  /// Minimum time between two progress reports.
  final Duration progressInterval;
}

/// Evidence that a copy stayed memory bounded.
final class CopyStats {
  const CopyStats({
    required this.bytes,
    required this.chunks,
    required this.bufferSize,
  });

  /// Bytes copied.
  final int bytes;

  /// Number of chunk writes.
  final int chunks;

  /// Size of the single buffer allocated for the copy.
  final int bufferSize;

  @override
  String toString() =>
      'CopyStats($bytes bytes, $chunks chunks, '
      'buffer $bufferSize)';
}

/// What a copy ended with.
sealed class CopyResult {
  const CopyResult();
}

/// The destination holds every byte of the source and has been flushed.
final class CopyCompleted extends CopyResult {
  const CopyCompleted(this.stats);

  /// How the copy went.
  final CopyStats stats;
}

/// The copy stopped at a chunk boundary because it was cancelled; the
/// destination has been deleted.
final class CopyCancelled extends CopyResult {
  const CopyCancelled(this.bytesCopied);

  /// Bytes written before stopping.
  final int bytesCopied;
}

/// The copy failed; the destination has been deleted.
final class CopyFailed extends CopyResult {
  const CopyFailed({
    required this.error,
    required this.duringRead,
    this.sourceChanged = false,
  });

  /// The underlying error.
  final ImportIoException error;

  /// True when reading the source failed, false when creating, writing or
  /// flushing the destination failed.
  final bool duringRead;

  /// True when the source ended early or grew while being copied.
  final bool sourceChanged;
}

/// Copies [expectedBytes] from [reader] to [writer] through one reusable
/// buffer of [chunkSize] bytes.
///
/// This is the only place bytes move. The heap cost is the one buffer no
/// matter how big the file is: each chunk is read into the same buffer and
/// written from it before the next read. [isCancelled] is checked before
/// every chunk. [onChunk] receives the running byte count after each write.
///
/// Returns null when cancelled, otherwise the stats. Errors of [reader] and
/// [writer] are rethrown wrapped in [ChunkCopyError].
Future<CopyStats?> copyInChunks({
  required ChunkReader reader,
  required ChunkWriter writer,
  required int expectedBytes,
  int chunkSize = defaultCopyChunkSize,
  bool Function()? isCancelled,
  void Function(int bytesCopied)? onChunk,
}) async {
  final buffer = Uint8List(chunkSize);
  var copied = 0;
  var chunks = 0;
  while (copied < expectedBytes) {
    if (isCancelled?.call() ?? false) return null;
    final want = min(chunkSize, expectedBytes - copied);
    final int got;
    try {
      got = await reader.readInto(buffer, want);
    } on ImportIoException catch (e) {
      throw ChunkCopyError(e, duringRead: true);
    }
    if (got <= 0) {
      throw ChunkCopyError(
        ImportIoException(
          ImportIoErrorKind.other,
          'The source ended after $copied of $expectedBytes bytes.',
        ),
        duringRead: true,
        sourceChanged: true,
      );
    }
    try {
      await writer.write(buffer, got);
    } on ImportIoException catch (e) {
      throw ChunkCopyError(e, duringRead: false);
    }
    copied += got;
    chunks++;
    onChunk?.call(copied);
  }
  if (isCancelled?.call() ?? false) return null;
  // The source must end exactly here; a longer file changed after validation.
  final int extra;
  try {
    extra = await reader.readInto(buffer, 1);
  } on ImportIoException catch (e) {
    throw ChunkCopyError(e, duringRead: true);
  }
  if (extra > 0) {
    throw ChunkCopyError(
      ImportIoException(
        ImportIoErrorKind.other,
        'The source grew beyond $expectedBytes bytes while being copied.',
      ),
      duringRead: true,
      sourceChanged: true,
    );
  }
  return CopyStats(bytes: copied, chunks: chunks, bufferSize: buffer.length);
}

/// A reader or writer failure inside [copyInChunks].
final class ChunkCopyError implements Exception {
  const ChunkCopyError(
    this.error, {
    required this.duringRead,
    this.sourceChanged = false,
  });

  /// The underlying error.
  final ImportIoException error;

  /// Whether the source side failed.
  final bool duringRead;

  /// Whether the source ended early or grew.
  final bool sourceChanged;

  @override
  String toString() => 'ChunkCopyError(read: $duringRead): $error';
}

/// Runs [job] on [fs]: create the destination, copy in chunks, flush once,
/// close. On cancel or failure the destination is closed and deleted before
/// returning. Progress goes to [onProgress] at most once per
/// [CopyJob.progressInterval], plus once at the end of a completed copy.
///
/// Shared by [InProcessCopyEngine] and the isolate engine, so both run the
/// same code path.
///
/// Durability: the destination is flushed (fsync on `dart:io`) once before it
/// is closed, not per chunk. A crash before that leaves only a temp file the
/// stale-import cleanup removes; the directory itself is not fsynced after
/// the later rename, so a power loss right after an import may lose the
/// rename, which the missing-file check then reports.
Future<CopyResult> runCopyJob(
  ImportFileSystem fs,
  CopyJob job, {
  required bool Function() isCancelled,
  void Function(int bytesCopied)? onProgress,
}) async {
  final watch = Stopwatch()..start();
  var lastReport = Duration.zero;
  var reported = false;
  void progress(int bytes, {bool force = false}) {
    if (onProgress == null) return;
    final now = watch.elapsed;
    if (force || !reported || now - lastReport >= job.progressInterval) {
      reported = true;
      lastReport = now;
      onProgress(bytes);
    }
  }

  ChunkReader? reader;
  ChunkWriter? writer;
  var created = false;
  var copied = 0;
  Future<void> discard() async {
    await _quietly(() async => writer?.close());
    writer = null;
    if (created) await _quietly(() => fs.delete(job.destination));
  }

  try {
    try {
      reader = await fs.openRead(job.source);
    } on ImportIoException catch (e) {
      return CopyFailed(error: e, duringRead: true);
    }
    try {
      writer = await fs.createWrite(job.destination);
      created = true;
    } on ImportIoException catch (e) {
      return CopyFailed(error: e, duringRead: false);
    }
    final CopyStats? stats;
    try {
      stats = await copyInChunks(
        reader: reader,
        writer: writer!,
        expectedBytes: job.expectedBytes,
        chunkSize: job.chunkSize,
        isCancelled: isCancelled,
        onChunk: (bytes) {
          copied = bytes;
          progress(bytes);
        },
      );
    } on ChunkCopyError catch (e) {
      await discard();
      return CopyFailed(
        error: e.error,
        duringRead: e.duringRead,
        sourceChanged: e.sourceChanged,
      );
    }
    if (stats == null) {
      await discard();
      return CopyCancelled(copied);
    }
    try {
      await writer!.flush();
      await writer!.close();
      writer = null;
    } on ImportIoException catch (e) {
      await discard();
      return CopyFailed(error: e, duringRead: false);
    }
    progress(stats.bytes, force: true);
    return CopyCompleted(stats);
  } finally {
    await _quietly(() async => reader?.close());
  }
}

Future<void> _quietly(Future<void> Function() action) async {
  try {
    await action();
  } on Object {
    // Best-effort cleanup; the stale-import cleanup catches what is left.
  }
}

/// Runs a [CopyJob] somewhere: in this isolate or a worker isolate.
abstract interface class CopyEngine {
  /// Copies [job], reporting the running byte count to [onProgress] and
  /// stopping at the next chunk boundary once [cancelToken] is cancelled.
  /// Never throws for I/O problems: they come back as [CopyFailed].
  Future<CopyResult> copy(
    CopyJob job, {
    required ImportCancelToken cancelToken,
    void Function(int bytesCopied)? onProgress,
  });
}

/// Runs copies in the calling isolate on any [ImportFileSystem].
///
/// The I/O is asynchronous, so the caller's event loop keeps running, but
/// the loop's bookkeeping happens on the caller's isolate. The app uses the
/// isolate engine from `package:golpo_core/library_import_io.dart`; this one
/// serves tests and file systems that cannot cross isolates.
final class InProcessCopyEngine implements CopyEngine {
  const InProcessCopyEngine(this.fileSystem);

  /// Where the bytes are read and written.
  final ImportFileSystem fileSystem;

  @override
  Future<CopyResult> copy(
    CopyJob job, {
    required ImportCancelToken cancelToken,
    void Function(int bytesCopied)? onProgress,
  }) => runCopyJob(
    fileSystem,
    job,
    isCancelled: () => cancelToken.isCancelled,
    onProgress: onProgress,
  );
}
