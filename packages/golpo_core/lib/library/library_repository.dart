/// The library repository interface used by the UI, import, downloads and
/// playback.
library;

import 'models.dart';

/// Why a repository call was refused.
enum LibraryErrorKind {
  /// An id does not exist.
  notFound,

  /// The destination of a move or create is not a folder.
  notAFolder,

  /// A folder cannot move into itself or one of its descendants.
  cycle,

  /// A new book id is already used.
  duplicateId,

  /// The ids given to reorder are not exactly the folder's children.
  invalidOrder,

  /// A title is empty after trimming.
  invalidTitle,

  /// A per-book speed is outside the supported range.
  invalidSpeed,

  /// A file path is absolute, climbs out with `..` or is otherwise unsafe.
  invalidPath,
}

/// Thrown when a repository call is refused. The library is left unchanged.
final class LibraryException implements Exception {
  const LibraryException(this.kind, this.message);

  /// Machine-readable reason.
  final LibraryErrorKind kind;

  /// Human-readable detail for logs.
  final String message;

  @override
  String toString() => 'LibraryException(${kind.name}): $message';
}

/// Books, folders and their manual order.
///
/// Every write that touches more than one row is one transaction: after a
/// failure or a crash the library reflects the whole change or none of it.
/// Order is dense: the children of a folder always have `sortOrder` 0..n-1.
abstract interface class LibraryRepository {
  /// Creates a book with its files and chapters at the end of
  /// [NewBook.parentId].
  Future<LibraryBook> createBook(NewBook book);

  /// Creates a folder at the end of [parentId] (the root when null).
  Future<LibraryFolder> createFolder({required String title, String? parentId});

  /// Books whose stored content hash equals [contentHash], oldest first.
  /// Used to find duplicate candidates (the hash is a fast, partial one, so
  /// callers confirm a match before trusting it).
  Future<List<LibraryBook>> findBooksByContentHash(String contentHash);

  /// Swaps the files and chapters of the book [bookId] for [files] and
  /// [chapters] and stores [contentHash], in one transaction. The id, title,
  /// author, cover, folder and position among siblings stay. Progress stays
  /// too, except that a position beyond the new duration is clamped to it
  /// (and a finished book's position moves to the new end). Throws
  /// [LibraryException] (`notFound`) when the book does not exist; the
  /// library is then unchanged.
  Future<LibraryBook> replaceBookContent(
    String bookId, {
    required String contentHash,
    required List<NewBookFile> files,
    required List<NewBookChapter> chapters,
  });

  /// The book or folder with [id], or null.
  Future<LibraryItem?> getItem(String id);

  /// The book with [id] together with files and chapters, or null.
  Future<BookDetails?> getBook(String id);

  /// Children of [parentId] (the root when null) in display order.
  Future<List<LibraryItem>> listChildren(String? parentId);

  /// Like [listChildren], emitting again after every change to the library.
  Stream<List<LibraryItem>> watchChildren(String? parentId);

  /// Renames a book or folder; the id does not change.
  Future<void> rename(String id, String title);

  /// Moves [id] into [newParentId] (the root when null), at [index] among its
  /// new siblings or at the end when null. Rejects cycles.
  Future<void> move(String id, {String? newParentId, int? index});

  /// Sets the order of the children of [parentId] to [orderedIds], which must
  /// list every child exactly once.
  Future<void> reorder(String? parentId, List<String> orderedIds);

  /// Deletes a book or folder; a folder takes everything inside it along, and
  /// the siblings close up. Progress, files and chapters cascade.
  Future<void> delete(String id);
}
