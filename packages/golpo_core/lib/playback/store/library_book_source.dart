/// [BookSource] over [LibraryRepository] and [StorageResolver].
library;

import 'dart:io';

import '../../library/library_repository.dart';
import '../../library/linked/document_access.dart';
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
///
/// A linked part (add-library design L6) plays from its document URI. Opening
/// checks it with [DocumentAccess]: a grant that is gone or a document that
/// cannot be read is a missing file too; when all that is wrong is that the
/// files are only in a cloud service, the failure says so
/// ([BookSourceException.notDownloaded]). Without a [DocumentAccess] every
/// linked part counts as missing.
final class LibraryBookSource implements BookSource {
  /// Creates the source. [fileExists] defaults to a `dart:io` check.
  LibraryBookSource(
    this._repo,
    this._resolver, {
    FileExists fileExists = _ioFileExists,
    this._documents,
  }) : _exists = fileExists;

  final LibraryRepository _repo;
  final StorageResolver _resolver;
  final FileExists _exists;
  final DocumentAccess? _documents;

  @override
  Future<PlayableBook> open(String bookId) async {
    final details = await _repo.getBook(bookId);
    if (details == null) {
      throw BookSourceException(BookSourceFailure.unknownBook, bookId);
    }
    if (details.files.isEmpty) {
      throw BookSourceException(BookSourceFailure.noFiles, bookId);
    }
    final stats = await _documentStats(details.files);
    final files = <PlayableFile>[];
    final missing = <int>[];
    final missingNames = <String>[];
    var notDownloaded = true;
    for (final f in details.files) {
      final link = f.link;
      final location = link != null
          ? link.documentUri
          : _resolver.tryResolveStored('Books/$bookId/${f.relativePath}');
      final present = link != null
          ? stats[link.documentUri]?.isReadable ?? false
          : location != null && await _exists(location);
      if (location == null || !present) {
        missing.add(f.index);
        notDownloaded &= stats[link?.documentUri]?.isOk ?? false;
        missingNames.add(fileDisplayName(f.relativePath));
        continue;
      }
      files.add(
        PlayableFile(
          index: f.index,
          location: location,
          duration: Duration(milliseconds: f.durationMs),
          name: link?.displayName,
        ),
      );
    }
    if (missing.isNotEmpty) {
      throw BookSourceException(
        BookSourceFailure.missingFiles,
        bookId,
        missingIndexes: missing,
        missingNames: missingNames,
        fileCount: details.files.length,
        notDownloaded: notDownloaded,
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

  /// What is known about the documents of [parts] that have a grant, by URI.
  Future<Map<String, DocumentStat>> _documentStats(List<BookFile> parts) async {
    final links = [
      for (final f in parts)
        if (f.link != null) f.link!,
    ];
    final documents = _documents;
    if (links.isEmpty || documents == null) return const {};
    final granted = {for (final g in await documents.persistedGrants()) g.uri};
    final stats = await documents.stat([for (final l in links) l.documentUri]);
    return {
      for (var i = 0; i < links.length; i++)
        if (granted.contains(links[i].grantUri) && i < stats.length)
          links[i].documentUri: stats[i],
    };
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
  Future<String?> nextBookId(String bookId) => _repo.nextBookAfter(bookId);
}
