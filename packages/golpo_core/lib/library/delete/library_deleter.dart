/// Deleting books and folders together with their files (add-library design
/// 14: delete always removes the files).
library;

import '../book_launcher.dart';
import '../import/import_file_system.dart';
import '../../src/companion/ingest/ingest_pipeline.dart' show TextIngestLayout;
import '../import/import_pipeline.dart';
import '../library_repository.dart';
import '../linked/document_access.dart';
import '../linked/grant_releaser.dart';
import '../models.dart';
import '../relative_path.dart';
import '../storage_root.dart';

/// How a delete ended.
sealed class DeleteResult {
  const DeleteResult();
}

/// Everything asked for is gone: rows, feature data, files and covers. Also
/// the answer for an id that no longer exists (delete is idempotent) and for
/// a book that is still being imported (its import owns the files).
final class DeleteCompleted extends DeleteResult {
  const DeleteCompleted(this.deletedBookIds);

  /// The books removed by this call.
  final List<String> deletedBookIds;
}

/// The books are gone from the library and their audio files are removed,
/// but a cover could not be removed. The leftovers are recorded and
/// [LibraryDeleter.sweepLeftovers] retries them.
final class DeleteCompletedWithLeftovers extends DeleteResult {
  const DeleteCompletedWithLeftovers(this.deletedBookIds, this.leftovers);

  /// The books removed by this call.
  final List<String> deletedBookIds;

  /// Paths (relative to the storage root) that are still on the device.
  final List<String> leftovers;
}

/// A file could not be removed (or the player could not unload the book), so
/// the book stays in the library. Books of a folder that were fully deleted
/// before the failure are listed in [deletedBookIds]; nothing else changed.
final class DeleteFailed extends DeleteResult {
  const DeleteFailed({
    required this.bookId,
    required this.bookTitle,
    required this.reason,
    this.deletedBookIds = const [],
  });

  /// The book that could not be removed.
  final String bookId;

  /// Its title, for the message shown to the user.
  final String bookTitle;

  /// Human-readable detail for logs.
  final String reason;

  /// Books deleted before the failure (only for a folder delete).
  final List<String> deletedBookIds;
}

/// What [LibraryDeleter.sweepLeftovers] did.
final class DeleteSweepReport {
  const DeleteSweepReport({
    required this.cleaned,
    required this.remaining,
    this.releasedGrants = const [],
    this.remainingGrants = const [],
  });

  /// Grant URIs released by this sweep.
  final List<String> releasedGrants;

  /// Grant URIs that could not be released yet.
  final List<String> remainingGrants;

  /// Book ids whose leftovers were removed.
  final List<String> cleaned;

  /// Book ids whose leftovers could not be removed yet.
  final List<String> remaining;
}

/// Deletes a book, or a folder with everything in it.
///
/// Order, per book (design decision 14 and the "Delete failure" scenario: a
/// file that cannot be removed leaves the book in the list):
///
/// 1. every affected book is unloaded through the [BookLauncher] (a no-op
///    for books that are not loaded), before any file is touched;
/// 2. a marker `PendingDelete/<book id>` is created, so a crash or a failure
///    from here on never loses track of the book's files and cover;
/// 3. the book directory `Books/<id>` is removed; when that fails the book is
///    left in the library (its row still describes what remains, the
///    missing-file flow covers the rest) and the call reports [DeleteFailed];
/// 4. the book's row goes in one transaction with its progress, chapters and
///    feature data (the registered cascades and hooks);
/// 5. the cover `Covers/<id>.jpg` is removed; when that fails the marker
///    stays and the result is [DeleteCompletedWithLeftovers]; otherwise the
///    marker is removed.
///
/// A book's companion text (add-companion-texts D12) is handled in step 4:
/// its link, chapter matches, reading position and correction points go with
/// the book's row in that transaction, and the text stays on the device as an
/// unlinked text, unless the caller asks for [delete] with `alsoDeleteText`:
/// then the text's row goes in the same transaction too and, after the
/// commit, its directory `Texts/<text id>` is removed. A directory that
/// cannot be removed is reported as a leftover (`Texts/<text id>`) and a
/// marker `PendingDelete/text-<text id>` lets [sweepLeftovers] retry; the
/// row is gone, so nothing refers to the directory.
///
/// A folder is deleted book by book, then the folder row (with its subfolders)
/// goes. A failure part way leaves the books not yet processed, and the
/// folder, in the library.
///
/// A linked part's file belongs to the user and is never touched: only the
/// directory `Books/<id>` is removed, whatever a part's path says. After the
/// book's row is gone (step 4), every grant in `linked_grants` that no
/// remaining part refers to is released (add-library design L5); a release
/// that fails leaves the grant's row behind and [sweepLeftovers] retries it,
/// so it never blocks the delete.
///
/// Only paths inside `Books/` and `Covers/` under the storage root are ever
/// deleted: ids and stored paths are validated, and the parent directory is
/// resolved through symbolic links and must stay inside the root.
final class LibraryDeleter {
  LibraryDeleter({
    required LibraryRepository repository,
    required this._resolver,
    required ImportFileSystem fileSystem,
    required this._launcher,
    DocumentAccess? documentAccess,
  }) : _documents = documentAccess,
       _repo = repository,
       _fs = fileSystem;

  final LibraryRepository _repo;
  final StorageResolver _resolver;
  final ImportFileSystem _fs;
  final BookLauncher _launcher;
  final DocumentAccess? _documents;
  late final GrantReleaser _grants = GrantReleaser(_repo, _documents);

  /// Directory under the storage root holding one empty marker file per book
  /// whose files or cover may still be on the device after a delete.
  static const pendingDirectory = 'PendingDelete';

  /// Marker names starting with this stand for the deleted text whose id
  /// follows; the sweep removes `Texts/<id>`.
  static const _textMarkerPrefix = 'text-';

  /// What deleting [id] would remove (for the confirmation).
  Future<DeletionImpact> impact(String id) => _repo.deletionImpact(id);

  /// Deletes the book or folder [id] with its files. Never throws for
  /// file-system or player problems; they come back as [DeleteFailed].
  ///
  /// [alsoDeleteText] applies to every book removed: its companion text is
  /// deleted instead of being kept as an unlinked text.
  Future<DeleteResult> delete(String id, {bool alsoDeleteText = false}) async {
    final impact = await _repo.deletionImpact(id);
    if (!impact.exists) return const DeleteCompleted([]);
    // Details first: a folder delete must not look books up after rows go.
    final details = <BookDetails>[];
    for (final bookId in impact.bookIds) {
      final d = await _repo.getBook(bookId);
      if (d != null) details.add(d);
    }
    for (final d in details) {
      try {
        await _launcher.unload(d.book.id);
      } on Object catch (e) {
        return DeleteFailed(
          bookId: d.book.id,
          bookTitle: d.book.title,
          reason: 'The player could not unload the book: $e',
        );
      }
    }
    final deleted = <String>[];
    final leftovers = <String>[];
    for (final d in details) {
      final failure = await _deleteBook(d, leftovers, alsoDeleteText);
      if (failure != null) {
        return DeleteFailed(
          bookId: d.book.id,
          bookTitle: d.book.title,
          reason: failure,
          deletedBookIds: deleted,
        );
      }
      deleted.add(d.book.id);
    }
    if ((await _repo.getItem(id)) != null) {
      try {
        // A folder: now holds subfolders only. A book was removed above.
        await _repo.delete(id);
      } on Object catch (e) {
        return DeleteFailed(
          bookId: id,
          bookTitle: (await _repo.getItem(id))?.title ?? id,
          reason: 'The folder could not be removed: $e',
          deletedBookIds: deleted,
        );
      }
    }
    return leftovers.isEmpty
        ? DeleteCompleted(deleted)
        : DeleteCompletedWithLeftovers(deleted, leftovers);
  }

  /// Returns null on success, or the reason the book could not be deleted.
  Future<String?> _deleteBook(
    BookDetails d,
    List<String> leftovers,
    bool alsoDeleteText,
  ) async {
    final id = d.book.id;
    final dir = _tryRelative('${ImportLayout.booksDirectory}/$id');
    if (dir == null) return 'The book id is not a safe directory name: $id';
    final marker = _marker(id);
    try {
      await _writeMarker(id);
      await _removeInside(ImportLayout.booksDirectory, dir);
    } on Object catch (e) {
      // Nothing was removed that the row does not still describe; the book
      // stays and a later delete retries. The marker is harmless: the sweep
      // clears it for a book that still exists.
      return '$e';
    }
    final textIds = alsoDeleteText
        ? (await _repo.deletionImpact(id)).textIds
        : const <String>[];
    try {
      await _repo.delete(id, alsoDeleteText: alsoDeleteText);
    } on Object catch (e) {
      return 'The files are gone but the library entry could not be '
          'removed: $e';
    }
    await _releaseGrantsOf(d);
    for (final textId in textIds) {
      if (!await _removeText(textId)) {
        leftovers.add('${TextIngestLayout.textsDirectory}/$textId');
      }
    }
    final coverLeftovers = <String>[];
    for (final cover in _coverPaths(d.book)) {
      try {
        await _removeInside(ImportLayout.coversDirectory, cover);
      } on Object {
        coverLeftovers.add(cover.value);
      }
    }
    leftovers.addAll(coverLeftovers);
    if (coverLeftovers.isEmpty) {
      try {
        await _fs.delete(_resolver.resolve(marker));
      } on Object {
        // A stale marker only makes the next sweep look once more.
      }
    }
    return null;
  }

  /// Removes the directory of the deleted text [textId]; true when it is
  /// gone. A marker `PendingDelete/text-<id>` stays when it is not, so
  /// [sweepLeftovers] retries (the text's row is already gone, so nothing
  /// refers to the directory).
  Future<bool> _removeText(String textId) async {
    try {
      final dir = TextIngestLayout.textDirectory(textId);
      await _writeMarker('$_textMarkerPrefix$textId');
      await _fs.delete(_resolver.resolve(dir));
      await _fs.delete(_resolver.resolve(_marker('$_textMarkerPrefix$textId')));
      return true;
    } on Object {
      return false;
    }
  }

  /// Releases the grants [d]'s parts held that no remaining part uses. Never
  /// throws: a failure leaves the `linked_grants` row for the sweep.
  Future<void> _releaseGrantsOf(BookDetails d) async {
    final candidates = <String>{
      for (final f in d.files)
        if (f.link != null) f.link!.grantUri,
    };
    await _grants.releaseUnused(candidates);
  }

  /// Releases each of [uris] and forgets the ones that worked; returns the
  /// ones that did not.
  Future<List<String>> _release(List<String> uris) => _grants.release(uris);

  /// The cover files that belong to [book]: the standard one and the stored
  /// one when it is a valid path directly inside `Covers/`.
  List<RelativePath> _coverPaths(LibraryBook book) {
    final paths = <RelativePath>[];
    final standard = _tryRelative(
      '${ImportLayout.coversDirectory}/${book.id}.jpg',
    );
    if (standard != null) paths.add(standard);
    final stored = book.coverPath == null
        ? null
        : RelativePath.tryParse(book.coverPath!);
    if (stored != null &&
        stored.segments.length == 2 &&
        stored.segments.first == ImportLayout.coversDirectory &&
        !paths.any((p) => p.value == stored.value)) {
      paths.add(stored);
    }
    return paths;
  }

  /// Retries the leftovers of earlier deletes: for every marker, when no book
  /// has the id any more, removes `Books/<id>` and the cover; then the marker.
  /// Call once on start. Never throws for file-system problems.
  Future<DeleteSweepReport> sweepLeftovers() async {
    final cleaned = <String>[];
    final remaining = <String>[];
    final String pending;
    List<String> names;
    var releasedGrants = <String>[];
    var remainingGrants = <String>[];
    try {
      final stale = await _repo.pendingGrantReleases();
      remainingGrants = await _release(stale);
      releasedGrants = [
        for (final u in stale)
          if (!remainingGrants.contains(u)) u,
      ];
    } on Object {
      // Retried on the next start.
    }
    try {
      pending = _resolver.resolve(RelativePath.parse(pendingDirectory));
      names = await _fs.list(pending);
    } on Object {
      return DeleteSweepReport(
        cleaned: const [],
        remaining: const [],
        releasedGrants: releasedGrants,
        remainingGrants: remainingGrants,
      );
    }
    for (final id in names) {
      if (id.startsWith(_textMarkerPrefix)) {
        try {
          final textId = id.substring(_textMarkerPrefix.length);
          await _fs.delete(
            _resolver.resolve(TextIngestLayout.textDirectory(textId)),
          );
          await _fs.delete('$pending/$id');
          cleaned.add(id);
        } on Object {
          remaining.add(id);
        }
        continue;
      }
      final dir = _tryRelative('${ImportLayout.booksDirectory}/$id');
      final cover = _tryRelative('${ImportLayout.coversDirectory}/$id.jpg');
      final marker = _marker(id);
      try {
        if (dir == null || cover == null) {
          // Not an id this deleter would have written: just drop the marker.
          await _fs.delete('$pending/$id');
          continue;
        }
        if (await _repo.getItem(id) == null) {
          await _removeInside(ImportLayout.booksDirectory, dir);
          await _removeInside(ImportLayout.coversDirectory, cover);
          cleaned.add(id);
        }
        await _fs.delete(_resolver.resolve(marker));
      } on Object {
        remaining.add(id);
      }
    }
    return DeleteSweepReport(
      cleaned: cleaned,
      remaining: remaining,
      releasedGrants: releasedGrants,
      remainingGrants: remainingGrants,
    );
  }

  // -- helpers ----------------------------------------------------------------

  RelativePath _marker(String id) =>
      RelativePath.parse('$pendingDirectory/$id');

  RelativePath? _tryRelative(String path) => RelativePath.tryParse(path);

  Future<void> _writeMarker(String id) async {
    final dir = _resolver.resolve(RelativePath.parse(pendingDirectory));
    await _fs.createDirectory(dir, recursive: true);
    try {
      final writer = await _fs.createWrite(_resolver.resolve(_marker(id)));
      await writer.close();
    } on ImportIoException catch (e) {
      if (e.kind != ImportIoErrorKind.alreadyExists) rethrow;
    }
  }

  /// Deletes [target] after proving that it sits directly below the real
  /// directory [topLevel] of the storage root. A symbolic link as the target
  /// is removed as a link (the file system never follows it).
  Future<void> _removeInside(String topLevel, RelativePath target) async {
    if (target.segments.length != 2 || target.segments.first != topLevel) {
      throw ImportIoException(
        ImportIoErrorKind.other,
        'Refusing to delete outside $topLevel: ${target.value}',
      );
    }
    final top = _resolver.resolve(RelativePath.parse(topLevel));
    if (await _fs.stat(top) == null) return;
    final root = await _fs.resolveLinks(_resolver.root.path);
    final realTop = await _fs.resolveLinks(top);
    if (!realTop.startsWith('$root/') && !realTop.startsWith('$root\\')) {
      throw ImportIoException(
        ImportIoErrorKind.other,
        '$topLevel leads outside the storage root.',
      );
    }
    await _fs.delete(_resolver.resolve(target));
  }
}
