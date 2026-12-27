/// What the engine plays: a book resolved into absolute files and chapters.
library;

import 'playback_state.dart' show fileDisplayName;

/// One playable file with its absolute location.
final class PlayableFile {
  /// Creates a file.
  const PlayableFile({
    required this.index,
    required this.location,
    required this.duration,
    this.name,
  });

  /// Zero-based play order.
  final int index;

  /// Absolute path or URI the backend can open.
  final String location;

  /// Stored duration; zero when unknown. The decoded duration reported by the
  /// backend wins over this.
  final Duration duration;

  /// Display name (no directories) when [location] does not carry one, such
  /// as a staged download file named by its ordinal; null otherwise.
  final String? name;

  /// The name to show for this file: [name], else the last segment of
  /// [location].
  String get displayName => name ?? fileDisplayName(location);

  @override
  bool operator ==(Object other) =>
      other is PlayableFile &&
      other.index == index &&
      other.location == location &&
      other.duration == duration &&
      other.name == name;

  @override
  int get hashCode => Object.hash(index, location, duration, name);

  @override
  String toString() => 'PlayableFile($index, $location, $duration)';
}

/// A chapter on the book's own timeline.
final class PlayableChapter {
  /// Creates a chapter.
  const PlayableChapter({
    required this.index,
    required this.title,
    required this.start,
    required this.end,
  });

  /// Zero-based order.
  final int index;

  /// Chapter title.
  final String title;

  /// Offset from the start of the book.
  final Duration start;

  /// Offset of the chapter's end from the start of the book.
  final Duration end;

  @override
  bool operator ==(Object other) =>
      other is PlayableChapter &&
      other.index == index &&
      other.title == title &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(index, title, start, end);

  @override
  String toString() => 'PlayableChapter($index, "$title", $start-$end)';
}

/// A book ready to hand to the engine.
final class PlayableBook {
  /// Creates a book.
  const PlayableBook({
    required this.id,
    required this.title,
    required this.files,
    this.author,
    this.coverLocation,
    this.chapters = const [],
  });

  /// Book id.
  final String id;

  /// Display title.
  final String title;

  /// Author, if known.
  final String? author;

  /// Absolute path or URI of the cover image, if any.
  final String? coverLocation;

  /// Files in play order (never empty).
  final List<PlayableFile> files;

  /// Chapters in order; empty for a book without chapter metadata.
  final List<PlayableChapter> chapters;

  @override
  bool operator ==(Object other) =>
      other is PlayableBook &&
      other.id == id &&
      other.title == title &&
      other.author == author &&
      other.coverLocation == coverLocation &&
      _listEquals(other.files, files) &&
      _listEquals(other.chapters, chapters);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    author,
    coverLocation,
    Object.hashAll(files),
    Object.hashAll(chapters),
  );

  @override
  String toString() => 'PlayableBook($id, "$title", ${files.length} files)';
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Why a book could not be opened.
enum BookSourceFailure {
  /// No such book.
  unknownBook,

  /// The book has no audio files.
  noFiles,

  /// One or more files that should be complete are not on disk.
  missingFiles,
}

/// Why a download that a book source plays from stopped delivering files
/// (carried by the [BookSourceException] of
/// [BookSource.watchAvailableFiles]).
enum DownloadStop {
  /// The user cancelled the download (its entry and staged files are gone).
  cancelled,

  /// The download failed and needs attention; a retry may restart it.
  failed,
}

/// Thrown by [BookSource.open] when a book cannot be played.
final class BookSourceException implements Exception {
  /// Creates the exception.
  const BookSourceException(
    this.failure,
    this.bookId, {
    this.missingIndexes = const [],
    this.missingNames = const [],
    this.fileCount,
    this.downloadStop,
    this.notDownloaded = false,
  });

  /// Why it failed.
  final BookSourceFailure failure;

  /// The book asked for.
  final String bookId;

  /// For [BookSourceFailure.missingFiles]: the file indexes that are gone.
  final List<int> missingIndexes;

  /// Display names (no directories) of the files in [missingIndexes], in the
  /// same order; empty when the source cannot name them.
  final List<String> missingNames;

  /// For [BookSourceFailure.missingFiles]: how many files the book has; null
  /// when the source does not say.
  final int? fileCount;

  /// For an error of [BookSource.watchAvailableFiles] about a download:
  /// why the download stopped; null otherwise.
  final DownloadStop? downloadStop;

  /// For [BookSourceFailure.missingFiles]: every file in [missingIndexes] is
  /// still there but only in a cloud service, so the user has to download it.
  final bool notDownloaded;

  /// Whether every file of the book is missing (known only when the source
  /// gives [fileCount]).
  bool get allFilesMissing {
    final count = fileCount;
    return failure == BookSourceFailure.missingFiles &&
        count != null &&
        missingIndexes.length >= count;
  }

  @override
  String toString() =>
      'BookSourceException(${failure.name}, $bookId, $missingIndexes)';
}

/// Resolves book ids into what the engine plays.
abstract interface class BookSource {
  /// The book with [bookId]: ordered files with absolute locations, chapters
  /// and title metadata. Throws [BookSourceException] with `unknownBook`,
  /// `noFiles` or `missingFiles`; a file counts as missing only when it is
  /// expected to be complete, so a book still downloading opens fine.
  Future<PlayableBook> open(String bookId);

  /// Emits the indexes of the files that are complete and playable: first
  /// the current set, then again on every change (downloads finishing). A
  /// fully local book emits one set holding every index and then stays
  /// quiet. The stream of an unknown book emits an empty set.
  ///
  /// For a book still downloading (the engine plays it while it downloads,
  /// handing a file's location to the player only once the file is in the
  /// set, so a location may point to a file that is not complete yet):
  ///
  /// - The source may emit an unchanged set to report that the download is
  ///   making progress; the engine treats every emission as progress, and
  ///   reports a wait as stalled after `PlaybackLimits.waitingStallTimeout`
  ///   without one.
  /// - When the missing files will no longer arrive (the download failed
  ///   or was cancelled) the stream emits a [BookSourceException] as an
  ///   error, `missingFiles` (or `unknownBook` when the book is gone), and
  ///   closes. A new call watches again (a restarted download).
  ///
  /// A fully local book never emits an error.
  Stream<Set<int>> watchAvailableFiles(String bookId);

  /// The book that follows [bookId] in its folder's display order, skipping
  /// folders; null when it is the last, or unknown.
  Future<String?> nextBookId(String bookId);
}
