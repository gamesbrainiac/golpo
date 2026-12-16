/// The small file-system surface the import pipeline needs.
///
/// The pipeline and the chunked copy loop only talk to these interfaces, so
/// they stay pure Dart and unit-testable with in-memory or fault-injecting
/// implementations. The `dart:io` implementation lives in
/// `package:golpo_core/library_import_io.dart`.
library;

import 'dart:typed_data';

/// Why a file-system call failed, as far as the import cares.
enum ImportIoErrorKind {
  /// The file or directory does not exist (or vanished).
  notFound,

  /// The device or quota is out of space.
  storageFull,

  /// The target of a create or rename already exists.
  alreadyExists,

  /// The operating system refused access.
  permissionDenied,

  /// A listing went over the depth or entry limit.
  limitExceeded,

  /// Anything else.
  other,
}

/// Thrown by [ImportFileSystem], [ChunkReader] and [ChunkWriter].
final class ImportIoException implements Exception {
  const ImportIoException(this.kind, this.message);

  /// Machine-readable reason.
  final ImportIoErrorKind kind;

  /// Human-readable detail for logs.
  final String message;

  @override
  String toString() => 'ImportIoException(${kind.name}): $message';
}

/// What [ImportFileSystem.stat] reports about an existing entry.
final class ImportEntryInfo {
  const ImportEntryInfo({required this.isFile, required this.sizeBytes});

  /// True for a regular file, false for a directory or anything else.
  final bool isFile;

  /// Size in bytes (0 for directories).
  final int sizeBytes;
}

/// Reads a file sequentially into caller-owned buffers.
abstract interface class ChunkReader {
  /// Reads up to [length] bytes into the start of [buffer] and returns how
  /// many were read; 0 means end of file.
  Future<int> readInto(Uint8List buffer, int length);

  /// Moves the read position to [position] bytes from the start.
  Future<void> setPosition(int position);

  /// Releases the file.
  Future<void> close();
}

/// Writes a new file from caller-owned buffers.
abstract interface class ChunkWriter {
  /// Writes the first [length] bytes of [buffer].
  Future<void> write(Uint8List buffer, int length);

  /// Makes the written bytes durable (fsync on `dart:io`).
  Future<void> flush();

  /// Releases the file.
  Future<void> close();
}

/// File operations on absolute paths. Every method throws
/// [ImportIoException] on failure.
abstract interface class ImportFileSystem {
  /// Information about [path], or null when nothing exists there.
  Future<ImportEntryInfo?> stat(String path);

  /// Opens the file at [path] for reading.
  Future<ChunkReader> openRead(String path);

  /// Creates a new file at [path] and opens it for writing. Fails with
  /// [ImportIoErrorKind.alreadyExists] when something is already there.
  Future<ChunkWriter> createWrite(String path);

  /// Creates the directory [path]. With [recursive] missing parents are
  /// created and an existing directory is fine; without it the call fails
  /// with [ImportIoErrorKind.alreadyExists] when [path] exists.
  Future<void> createDirectory(String path, {bool recursive = false});

  /// Renames the file [from] to [to] in the same directory. The pipeline
  /// checks that [to] is free first; implementations may overwrite.
  Future<void> rename(String from, String to);

  /// Deletes the file or directory (with its contents) at [path]. Nothing
  /// there is not an error.
  Future<void> delete(String path);

  /// Names (not paths) of the entries directly inside directory [path]; an
  /// empty list when the directory does not exist.
  Future<List<String>> list(String path);

  /// [path] with symbolic links resolved, used to check that the library
  /// directory does not lead outside the storage root.
  Future<String> resolveLinks(String path);
}
