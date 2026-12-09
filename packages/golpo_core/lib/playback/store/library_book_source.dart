/// [BookSource] over [LibraryRepository] and [StorageResolver].
library;

import 'dart:io';

import '../../library/library_repository.dart';
import '../../library/models.dart';
import '../../library/storage_root.dart';
import '../book_source.dart';
import '../playback_state.dart';

/// Tells whether a file exists at an absolute path.
typedef FileExists = Future<bool> Function(String path);

Future<bool> _ioFileExists(String path) => File(path).exists();

/// Resolves library books into [PlayableBook]s.
///
/// Files live under `Books/<book id>/` in the storage root (add-library
/// design); a file name is stored relative to that directory. Every file of a
/// library book counts as complete, so a missing file is a
/// [BookSourceFailure.missingFiles] failure.
final class LibraryBookSource implements BookSource {
  /// Creates the source. [fileExists] defaults to a `dart:io` check.
  LibraryBookSource(
    this._repo,
    this._resolver, {
    FileExists fileExists = _ioFileExists,
  }) : _exists = fileExists;

  final LibraryRepository _repo;
  final StorageResolver _resolver;
  final FileExists _exists;

  @override
  Future<PlayableBook> open(String bookId) async {
    final details = await _repo.getBook(bookId);
    if (details == null) {
      throw BookSourceException(BookSourceFailure.unknownBook, bookId);
    }
    if (details.files.isEmpty) {
      throw BookSourceException(BookSourceFailure.noFiles, bookId);
    }
    final files = <PlayableFile>[];
    final missing = <int>[];
    final missingNames = <String>[];
    for (final f in details.files) {
      final location = _resolver.tryResolveStored(
        'Books/$bookId/${f.relativePath}',
      );
      if (location == null || !await _exists(location)) {
        missing.add(f.index);
        missingNames.add(fileDisplayName(f.relativePath));
        continue;
      }
      files.add(
        PlayableFile(
          index: f.index,
          location: location,
          duration: Duration(milliseconds: f.durationMs),
        ),
      );
    }
    if (missing.isNotEmpty) {
      throw BookSourceException(
        BookSourceFailure.missingFiles,
        bookId,
        missingIndexes: missing,
        missingNames: missingNames,
      );
    }
    final cover = details.book.coverPath;
    return PlayableBook(
      id: bookId,
      title: details.book.title,
      author: details.book.author,
      coverLocation: cover == null ? null : _resolver.tryResolveStored(cover),
      files: files,
      chapters: [
        for (final c in details.chapters)
          PlayableChapter(
            index: c.index,
            title: c.title,
            start: Duration(milliseconds: c.startMs),
            end: Duration(milliseconds: c.endMs),
          ),
      ],
    );
  }

  @override
  Stream<Set<int>> watchAvailableFiles(String bookId) async* {
    final details = await _repo.getBook(bookId);
    yield {
      if (details != null)
        for (final f in details.files) f.index,
    };
  }

  @override
  Future<String?> nextBookId(String bookId) async {
    final item = await _repo.getItem(bookId);
    if (item is! LibraryBook) return null;
    final siblings = await _repo.listChildren(item.parentId);
    final at = siblings.indexWhere((s) => s.id == bookId);
    if (at < 0) return null;
    for (final s in siblings.skip(at + 1)) {
      if (s is LibraryBook) return s.id;
    }
    return null;
  }
}
