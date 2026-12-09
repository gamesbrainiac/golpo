/// Requests, progress events and outcomes of the import pipeline.
library;

import '../metadata_reader.dart';
import '../models.dart';
import 'chunked_copy.dart';

/// One book to import from one or more source files.
final class ImportRequest {
  ImportRequest({
    required List<String> sourcePaths,
    this.bookId,
    this.idempotencyKey,
    this.parentId,
    this.title,
    this.sourceId,
    this.sourceUrl,
    this.coverFilePath,
  }) : sourcePaths = List.unmodifiable(sourcePaths);

  /// An image file (JPEG or PNG) to use as the cover when none of the audio
  /// files carries one. It is re-encoded to the bounded size and stored
  /// under `Covers/`; the source file is never changed. A missing, oversized
  /// or unreadable image is ignored: the book then has no cover.
  final String? coverFilePath;

  /// Absolute paths of the audio files, in play order.
  final List<String> sourcePaths;

  /// Pre-assigned book id (the download manager assigns it at enqueue); a new
  /// UUID when null. The book directory is named after it.
  final String? bookId;

  /// Caller's idempotency key. The pipeline only carries it through to the
  /// outcome; making a repeated delivery a no-op is the job of the
  /// completed-download entry point (task 2.9).
  final String? idempotencyKey;

  /// Destination folder; null for the library root.
  final String? parentId;

  /// Title to use when the files carry none (for example a folder name).
  final String? title;

  /// Source label stored with the book.
  final String? sourceId;

  /// Download link stored with the book.
  final String? sourceUrl;
}

/// The stages an import passes through, in order.
enum ImportStage {
  /// Checking that every source exists, is a readable file of a supported
  /// format.
  validating,

  /// Computing the content hash of every source.
  hashing,

  /// Copying the sources into the library storage.
  copying,

  /// Reading tags, chapters and duration from the copied files.
  readingMetadata,

  /// Writing the book to the library database.
  persisting,
}

/// Why a file (or the whole import) failed.
enum ImportFailureKind {
  /// The request itself is unusable (no files, or an invalid book id).
  invalidRequest,

  /// The extension is not one of the supported audio formats.
  unsupportedFormat,

  /// The source does not exist or vanished during the import.
  sourceMissing,

  /// The source file has no bytes.
  emptyFile,

  /// The extension is supported but the bytes are not that format.
  contentMismatch,

  /// The source exists but is not a readable regular file.
  sourceUnreadable,

  /// The source got shorter or longer while it was being copied.
  sourceChanged,

  /// The metadata reader could not read the copied file.
  metadataUnreadable,

  /// The device ran out of space.
  storageFull,

  /// The destination book directory or file already exists, or the book id
  /// is already used in the library.
  destinationCollision,

  /// Creating, writing or renaming in the library storage failed otherwise.
  writeFailed,

  /// The database refused the book.
  persistFailed,
}

/// A failure, tied to a source file when [sourcePath] is set.
final class ImportFailure {
  const ImportFailure({
    required this.kind,
    required this.message,
    this.sourcePath,
    this.metadataErrorKind,
  });

  /// Machine-readable reason.
  final ImportFailureKind kind;

  /// Human-readable detail for logs.
  final String message;

  /// The source file concerned, or null for the whole import.
  final String? sourcePath;

  /// The reader's reason when [kind] is [ImportFailureKind.metadataUnreadable].
  final MetadataReadErrorKind? metadataErrorKind;

  @override
  String toString() =>
      'ImportFailure(${kind.name}${sourcePath == null ? '' : ', $sourcePath'})'
      ': $message';
}

/// A source file that ended up in the library.
final class ImportedFile {
  const ImportedFile({
    required this.sourcePath,
    required this.relativePath,
    required this.contentHash,
    required this.metadata,
    required this.copy,
  });

  /// Where it came from.
  final String sourcePath;

  /// Where it is now, relative to the storage root.
  final String relativePath;

  /// Its partial content hash.
  final String contentHash;

  /// What the metadata reader found.
  final AudioMetadata metadata;

  /// How the copy went (proves the chunked, bounded copy).
  final CopyStats copy;
}

/// How an import ended.
sealed class ImportOutcome {
  const ImportOutcome({this.idempotencyKey});

  /// The request's idempotency key, passed through.
  final String? idempotencyKey;
}

/// The book is in the library with all its files in place.
final class ImportSucceeded extends ImportOutcome {
  const ImportSucceeded({
    required this.book,
    required this.files,
    this.keptBothWith,
    super.idempotencyKey,
  });

  /// The existing book this one duplicates and was kept next to, when the
  /// user chose "keep both"; null for an ordinary import.
  final LibraryBook? keptBothWith;

  /// The new book.
  final LibraryBook book;

  /// Its files in play order.
  final List<ImportedFile> files;

  /// Id of the new book.
  String get bookId => book.id;
}

/// Nothing was added; every file the import created has been removed.
final class ImportFailed extends ImportOutcome {
  const ImportFailed(this.failures, {super.idempotencyKey});

  /// Per-file failures (and import-wide ones without a source path).
  final List<ImportFailure> failures;
}

/// The import was cancelled before persisting; nothing was added and every
/// file the import created has been removed. This is not an error.
final class ImportCancelled extends ImportOutcome {
  const ImportCancelled(this.stage, {super.idempotencyKey});

  /// The stage that was running when the cancel took effect.
  final ImportStage stage;
}

/// A hook decided not to import (for example a duplicate the user skips).
final class ImportSkipped extends ImportOutcome {
  const ImportSkipped(this.reason, {this.duplicateOf, super.idempotencyKey});

  /// Why, for the summary.
  final String reason;

  /// The existing book when this is a skipped duplicate.
  final LibraryBook? duplicateOf;
}

/// The incoming files replaced the content of an existing book (the user
/// chose "replace" on a duplicate). The book keeps its id, progress, title
/// and place in its folder; no new book was added.
final class ImportReplaced extends ImportOutcome {
  const ImportReplaced({
    required this.book,
    required this.files,
    super.idempotencyKey,
  });

  /// The existing book, now holding the new files.
  final LibraryBook book;

  /// Its new files in play order.
  final List<ImportedFile> files;

  /// Id of the replaced book.
  String get bookId => book.id;
}

/// Something the import reports while running.
sealed class ImportEvent {
  const ImportEvent();
}

/// Where a running import stands.
///
/// Emitted on every stage change, when a file starts and finishes copying,
/// and in between at most once per progress interval (100 ms by default).
final class ImportProgress extends ImportEvent {
  const ImportProgress({
    required this.stage,
    required this.fileIndex,
    required this.fileCount,
    required this.fileName,
    required this.fileBytesCopied,
    required this.fileBytesTotal,
    required this.bytesCopied,
    required this.bytesTotal,
  });

  /// Current stage.
  final ImportStage stage;

  /// Zero-based index of the current file.
  final int fileIndex;

  /// Number of files in the import.
  final int fileCount;

  /// File name of the current source.
  final String fileName;

  /// Bytes of the current file copied so far.
  final int fileBytesCopied;

  /// Size of the current file (0 before validation).
  final int fileBytesTotal;

  /// Bytes of all files copied so far.
  final int bytesCopied;

  /// Size of all files (0 before validation).
  final int bytesTotal;

  @override
  String toString() =>
      'ImportProgress(${stage.name}, file ${fileIndex + 1}/$fileCount, '
      '$bytesCopied/$bytesTotal)';
}

/// The last event of an import.
final class ImportFinished extends ImportEvent {
  const ImportFinished(this.outcome);

  /// How it ended.
  final ImportOutcome outcome;
}
