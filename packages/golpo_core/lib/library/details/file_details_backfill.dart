/// Reads the narrator, series and ISBN from the tags of the books that were
/// in the library before Golpo kept those details (complete-book-details
/// task 2.3).
///
/// One book is read once: when its files could be read, the book is written
/// down as done in the library's `settings` table (no schema change) and never
/// read again, also after a restart. A book whose file is missing, moved,
/// revoked, still in the cloud or still being imported is skipped without a
/// word and looked at again by a later run, which finds it done as soon as
/// the file is back.
///
/// Nothing here puts a file name, a path or a tag value into an error or a
/// message.
library;

import 'dart:async';
import 'dart:io';

import '../availability/book_availability.dart' show bookFileStoredPath;
import '../book_metadata.dart';
import '../file_details.dart';
import '../import/import_cancel_token.dart';
import '../import/import_pipeline.dart' show ImportLayout;
import '../library_repository.dart';
import '../linked/document_access.dart';
import '../linked/linked_document_reader.dart';
import '../metadata_reader.dart';
import '../models.dart';
import '../settings_store.dart';
import '../storage_root.dart';

/// What one [FileDetailsBackfill.run] did, in numbers of books.
final class FileDetailsBackfillResult {
  const FileDetailsBackfillResult({
    this.read = 0,
    this.skipped = 0,
    this.alreadyDone = 0,
    this.cancelled = false,
  });

  /// Books whose files were read and which are done now.
  final int read;

  /// Books left for a later run: a file could not be read.
  final int skipped;

  /// Books done in an earlier run.
  final int alreadyDone;

  /// Whether the run was stopped by its token.
  final bool cancelled;
}

/// The one-time reading of the files of the existing books.
final class FileDetailsBackfill {
  FileDetailsBackfill({
    required LibraryRepository repository,
    required this._resolver,
    required this._settings,
    required this._reader,
    this._documents,
    this._linkedReader,
    this.untilFree,
    this.batchSize = 3,
    this.pause = const Duration(milliseconds: 100),
  }) : _repo = repository;

  final LibraryRepository _repo;
  final StorageResolver _resolver;
  final SettingsStore _settings;
  final MetadataReader _reader;
  final DocumentAccess? _documents;
  final LinkedDocumentReader? _linkedReader;

  /// Completes when no book is being imported; asked before every batch, so no
  /// batch starts during an import. Completing at once means "free".
  final Future<void> Function()? untilFree;

  /// How many books are read at the same time.
  final int batchSize;

  /// Rest between two batches, so playback and the screen keep their turn.
  final Duration pause;

  /// The setting that marks [bookId] as done.
  static String doneKey(String bookId) => 'details.file-read.$bookId';

  /// Reads every book that is not done yet, a few at a time. Safe to call
  /// again at any time, also while another run is going on elsewhere: a book
  /// read twice gets the same values.
  Future<FileDetailsBackfillResult> run({
    ImportCancelToken? cancelToken,
  }) async {
    var read = 0;
    var skipped = 0;
    var alreadyDone = 0;
    List<String> ids;
    Set<String> done;
    try {
      done = (await _settings.readAll()).keys.toSet();
      ids = await _bookIds(cancelToken);
    } on Object {
      return const FileDetailsBackfillResult();
    }
    final pending = <String>[];
    for (final id in ids) {
      if (done.contains(doneKey(id))) {
        alreadyDone++;
      } else {
        pending.add(id);
      }
    }
    for (var i = 0; i < pending.length; i += batchSize) {
      if (!await _waitUntilFree(cancelToken)) {
        return FileDetailsBackfillResult(
          read: read,
          skipped: skipped,
          alreadyDone: alreadyDone,
          cancelled: true,
        );
      }
      final batch = pending.skip(i).take(batchSize);
      final outcomes = await Future.wait([for (final id in batch) _one(id)]);
      for (final ok in outcomes) {
        ok ? read++ : skipped++;
      }
      if (pause > Duration.zero) await Future<void>.delayed(pause);
    }
    return FileDetailsBackfillResult(
      read: read,
      skipped: skipped,
      alreadyDone: alreadyDone,
    );
  }

  /// False when the token fired while waiting.
  Future<bool> _waitUntilFree(ImportCancelToken? token) async {
    final wait = untilFree;
    if (wait == null) return !(token?.isCancelled ?? false);
    final cancelled = token?.whenCancelled.then((_) => false);
    final free = wait().then((_) => true);
    final ok = await (cancelled == null ? free : Future.any([free, cancelled]));
    return ok && !(token?.isCancelled ?? false);
  }

  Future<List<String>> _bookIds(ImportCancelToken? token) async {
    final ids = <String>[];
    final folders = <String?>[null];
    while (folders.isNotEmpty) {
      if (token?.isCancelled ?? false) break;
      for (final item in await _repo.listChildren(folders.removeLast())) {
        switch (item) {
          case LibraryFolder():
            folders.add(item.id);
          case LibraryBook():
            ids.add(item.id);
        }
      }
    }
    return ids;
  }

  /// Reads one book; true when it is done.
  Future<bool> _one(String id) async {
    try {
      final details = await _repo.getBook(id);
      if (details == null || details.files.isEmpty) return false;
      if (_isBeingImported(id)) return false;
      final parts = <AudioMetadata>[];
      for (final file in details.files) {
        final tags = await _readFile(id, file);
        if (tags == null) return false;
        parts.add(tags);
      }
      final values = fileDetailsOf(parts);
      final author = fileAuthorOf(parts);
      if (values != null || author != null) {
        await _repo.fillMissingDetails(
          id,
          author: author,
          details: values,
          source: const DetailSource.file(),
        );
      }
      await _settings.setBool(doneKey(id), true);
      return true;
    } on Object {
      // A book that cannot be read now is looked at again by a later run.
      return false;
    }
  }

  bool _isBeingImported(String bookId) {
    final marker = _resolver.tryResolveStored(
      ImportLayout.bookDirectory(bookId)
          .join(ImportLayout.inProgressMarker)
          .value,
    );
    return marker != null && File(marker).existsSync();
  }

  /// The tags of one file of a book; null when it cannot be read now.
  Future<AudioMetadata?> _readFile(String bookId, BookFile file) async {
    final link = file.link;
    if (link == null) {
      final path = _resolver.tryResolveStored(
        bookFileStoredPath(bookId, file.relativePath),
      );
      if (path == null) return null;
      try {
        return await _reader.read(path);
      } on MetadataReadException {
        return null;
      }
    }
    final documents = _documents;
    final linked = _linkedReader;
    final format = AudioFormat.fromExtension(link.displayName);
    if (documents == null || linked == null || format == null) return null;
    OpenedDocument doc;
    try {
      doc = await documents.open(link.documentUri);
    } on DocumentException {
      return null;
    }
    try {
      return await linked.readMetadata(link.documentUri, doc, format);
    } on MetadataReadException {
      return null;
    } finally {
      try {
        await documents.close(doc.handle);
      } on Object {
        // A handle that will not close is not the book's problem.
      }
    }
  }
}
