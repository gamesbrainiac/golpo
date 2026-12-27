/// Whether the audio files of a library book are on disk.
library;

import '../import/import_cancel_token.dart';

/// How much of a book can be played.
enum AvailabilityStatus {
  /// Every file is present (also true for a book that has no files).
  available,

  /// Some files of a multi-file book are missing; the others can be played.
  partial,

  /// Every file of the book is missing.
  missing,
}

/// The result of checking one book. Computed from the disk, never stored: the
/// database schema has no availability column, so a restart or a restored
/// file needs no migration or repair, only a new check.
///
/// A file counts as missing when its stored path is invalid (the path rules
/// of `RelativePath`), nothing exists at the resolved path, or what exists is
/// not a regular file (a directory, a dangling link). This is the same test
/// `LibraryBookSource` applies when a book is opened, so the list and the
/// player agree. A zero-length file is present: the player reports it as
/// undecodable, which is a different error from "File missing".
final class BookAvailability {
  /// Creates a result; [missingFileIndexes] must be sorted and unique.
  BookAvailability({
    required this.bookId,
    required this.fileCount,
    required List<int> missingFileIndexes,
    List<int> revokedFileIndexes = const [],
    List<int> notDownloadedFileIndexes = const [],
  }) : missingFileIndexes = List.unmodifiable(missingFileIndexes),
       revokedFileIndexes = List.unmodifiable(revokedFileIndexes),
       notDownloadedFileIndexes = List.unmodifiable(notDownloadedFileIndexes);

  /// The checked book.
  final String bookId;

  /// How many files the book has.
  final int fileCount;

  /// `BookFile.index` of every file that is missing, ascending.
  final List<int> missingFileIndexes;

  /// The part of [missingFileIndexes] whose linked document may still exist
  /// but Golpo's access to it was removed (add-library design L7); the other
  /// missing files are gone (deleted, moved or renamed). Always empty for a
  /// copied file.
  final List<int> revokedFileIndexes;

  /// The part of [missingFileIndexes] whose linked file is still where it was
  /// but only in a cloud service (iOS: iCloud Drive), so it cannot be played
  /// until the user downloads it. Golpo never starts that download.
  final List<int> notDownloadedFileIndexes;

  /// Whether every missing file only has to be downloaded: the book says
  /// "Not downloaded" instead of "File missing".
  bool get needsDownload =>
      missingFileIndexes.isNotEmpty &&
      notDownloadedFileIndexes.length >= missingFileIndexes.length;

  /// Whether every missing file is missing because access to it was removed:
  /// the screen reader text then says so instead of "file missing".
  bool get accessRemoved =>
      missingFileIndexes.isNotEmpty &&
      revokedFileIndexes.length >= missingFileIndexes.length;

  /// The overall state.
  AvailabilityStatus get status {
    if (missingFileIndexes.isEmpty) return AvailabilityStatus.available;
    return missingFileIndexes.length >= fileCount
        ? AvailabilityStatus.missing
        : AvailabilityStatus.partial;
  }

  /// Whether every file is present.
  bool get isAvailable => status == AvailabilityStatus.available;

  @override
  bool operator ==(Object other) =>
      other is BookAvailability &&
      other.bookId == bookId &&
      other.fileCount == fileCount &&
      _sameInts(other.missingFileIndexes, missingFileIndexes) &&
      _sameInts(other.revokedFileIndexes, revokedFileIndexes) &&
      _sameInts(other.notDownloadedFileIndexes, notDownloadedFileIndexes);

  @override
  int get hashCode => Object.hash(bookId, fileCount, missingFileIndexes.length);

  @override
  String toString() =>
      'BookAvailability($bookId, ${status.name}, '
      'missing $missingFileIndexes of $fileCount)';
}

bool _sameInts(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// What a [FileExistenceChecker] found.
final class ExistenceReport {
  const ExistenceReport({required this.missing, required this.workerName});

  /// The checked paths that are not regular files.
  final Set<String> missing;

  /// `Isolate.debugName` of the isolate that did the I/O.
  final String? workerName;
}

/// Checks a batch of absolute paths. Implementations in `dart:io` live in
/// `library_availability_io.dart`.
abstract interface class FileExistenceChecker {
  /// Which of [paths] are missing, or null when [cancelToken] was cancelled
  /// before the answer was ready.
  Future<ExistenceReport?> check(
    List<String> paths, {
    ImportCancelToken? cancelToken,
  });
}

/// The stored path of a book file: files live under `Books/<book id>/` in the
/// storage root and `BookFile.relativePath` is relative to that directory.
String bookFileStoredPath(String bookId, String relativePath) =>
    'Books/$bookId/$relativePath';
