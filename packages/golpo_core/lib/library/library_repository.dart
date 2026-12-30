/// The library repository interface used by the UI, import, downloads and
/// playback.
library;

import 'book_metadata.dart';
import 'library_filter.dart';
import 'library_sort.dart';
import 'models.dart';

/// The longest folder name accepted, in characters (after trimming).
const maxFolderNameLength = 200;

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

  /// A sibling folder already has this name (compared trimmed, ignoring case,
  /// diacritics and runs of whitespace).
  nameConflict,

  /// A folder name is longer than [maxFolderNameLength].
  nameTooLong,

  /// A file path is absolute, climbs out with `..` or is otherwise unsafe.
  invalidPath,

  /// A move cannot be undone: an item is no longer where the move put it.
  changedSince,

  /// A release date, language or ISBN is not one.
  invalidDetail,

  /// The database refused a detail of a book, or a summary.
  writeFailed,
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

  /// Children of [parentId] in the order of [sort], skipping the first
  /// [offset] and returning at most [limit] (all when null). The order is
  /// total (see [LibrarySort]), so consecutive pages never skip or repeat an
  /// item while the library does not change in between. [filter] keeps only
  /// the books of that listening status (folders always stay), in the same
  /// query, so paging counts the filtered rows.
  Future<List<LibraryItem>> listChildrenSorted(
    String? parentId,
    LibrarySort sort, {
    LibraryStatusFilter filter = LibraryStatusFilter.all,
    int offset = 0,
    int? limit,
  });

  /// Like [listChildrenSorted], emitting again after every change to the
  /// children or to the progress of a book (it moves the recently played
  /// order).
  Stream<List<LibraryItem>> watchChildrenSorted(
    String? parentId,
    LibrarySort sort, {
    LibraryStatusFilter filter = LibraryStatusFilter.all,
    int offset = 0,
    int? limit,
  });

  /// Books and folders whose title or (for books) author contains [query],
  /// ignoring case and Latin diacritics (see `normalizeTitle`; other scripts
  /// match themselves exactly), anywhere in the library. Folders come first,
  /// then by normalised title; the order is total, so pages never skip or
  /// repeat. Skips [offset] and returns at most [limit] (all when null). A
  /// blank query matches nothing. Each hit carries its folder path.
  Future<List<LibrarySearchHit>> searchLibrary(
    String query, {
    int offset = 0,
    int? limit,
  });

  /// Like [searchLibrary], emitting again after every change to the items.
  Stream<List<LibrarySearchHit>> watchSearch(
    String query, {
    int offset = 0,
    int? limit,
  });

  /// Renames a book or folder; the id does not change. A folder name must not
  /// collide with a sibling folder (`nameConflict`) and must not be longer
  /// than [maxFolderNameLength] (`nameTooLong`).
  Future<void> rename(String id, String title);

  /// Moves [id] into [newParentId] (the root when null), at [index] among its
  /// new siblings or at the end when null. Rejects cycles (`cycle`) and a
  /// folder whose name a destination folder already uses (`nameConflict`).
  /// Moving to the place the item already holds changes nothing.
  Future<void> move(String id, {String? newParentId, int? index});

  /// Moves every item of [ids] into [newParentId] (the root when null) in one
  /// transaction: all of them or none. They land together at [index] among the
  /// siblings that stay (or at the end when null), in the order of [ids];
  /// duplicate ids count once. Refuses the same things as [move], also when
  /// two moved folders share a name. The answer takes it back ([undoMove]).
  Future<LibraryMoveUndo> moveAll(
    List<String> ids, {
    String? newParentId,
    int? index,
  });

  /// Creates a folder in [parentId] (the root when null) and moves every item
  /// of [ids] into it, in that order, in one transaction.
  ///
  /// The folder takes the place of [at], else of the first of [ids] in
  /// [parentId], else it is the last. With [numberTitle] a [title] that a
  /// folder there already has gets the first free number (`New folder 2`);
  /// without it that is refused (`nameConflict`), also when the folder of that
  /// name is one of [ids]. Refuses the same things as [moveAll].
  Future<({LibraryFolder folder, LibraryMoveUndo undo})> moveIntoNewFolder(
    List<String> ids, {
    required String title,
    bool numberTitle = false,
    String? parentId,
    String? at,
  });

  /// Takes back a [moveAll] or a [moveIntoNewFolder], in one transaction: every
  /// item is in its former folder, every folder it touched has its former
  /// order and the folder it created is gone.
  ///
  /// What came to one of those folders since stays, after the others; a
  /// created folder that holds something else by now stays too. Refused with
  /// the library unchanged when a moved item is no longer where the move put
  /// it (`changedSince`), its former folder is gone (`notFound`) or has a
  /// folder of the same name by now (`nameConflict`).
  Future<void> undoMove(LibraryMoveUndo undo);

  /// The book after [bookId] in its folder's display order, skipping folders,
  /// or null when it is the last book of the folder (playback stops there; it
  /// does not continue into other folders). Null for an unknown id.
  Future<String?> nextBookAfter(String bookId);

  /// The book before [bookId] in its folder's display order, skipping
  /// folders, or null for the first book of the folder.
  Future<String?> previousBookBefore(String bookId);

  /// Sets the order of the children of [parentId] to [orderedIds], which must
  /// list every child exactly once.
  Future<void> reorder(String? parentId, List<String> orderedIds);

  /// Deletes a book or folder; a folder takes everything inside it along, and
  /// the siblings close up. Progress, files and chapters cascade.
  ///
  /// A companion text linked to a deleted book is unlinked (it stays as an
  /// unlinked text) unless [alsoDeleteText] is true, which removes its row
  /// in the same transaction. Its files are the caller's to remove (see
  /// [DeletionImpact.textIds]).
  Future<void> delete(String id, {bool alsoDeleteText = false});

  /// Every grant URI that at least one book part refers to (add-library
  /// design L2, L5): a grant outside this set covers no book, so it may be
  /// released.
  Future<Set<String>> referencedGrantUris();

  /// Points parts of the linked book [bookId] at other documents (add-library
  /// design L7, "Find the file"): [links] maps `BookFile.index` to the new
  /// location and size. Part ids, durations, chapters, progress and metadata
  /// stay. The new grants are recorded in `linked_grants`; the old ones stay
  /// until the caller releases them (see `claimGrantsForRelease`). One
  /// transaction. Throws [LibraryException] (`notFound`) for an unknown book
  /// or a part index it does not have; the library is then unchanged.
  Future<void> relinkParts(
    String bookId,
    Map<int, ({LinkedLocation link, int sizeBytes})> links,
  );

  /// What [delete] of [id] would remove: the books at or below it (a book is
  /// its own only entry) and the folders below it, not counting [id] itself.
  /// Empty (`exists` false) for an unknown id. Read only; the confirmation
  /// dialog shows these counts.
  Future<DeletionImpact> deletionImpact(String id);

  /// Of the grant URIs in [candidates], those that no book part refers to any
  /// more. Each is recorded in `linked_grants` (when not yet there), so a
  /// release that fails stays findable through [pendingGrantReleases].
  Future<List<String>> claimGrantsForRelease(Iterable<String> candidates);

  /// Every grant in `linked_grants` that no book part refers to.
  Future<List<String>> pendingGrantReleases();

  /// Drops the `linked_grants` rows of [uris] after the grants were released.
  Future<void> forgetGrants(Iterable<String> uris);

  /// The details of [bookId] and where each came from, or null when there is
  /// no such book.
  Future<BookMetadata?> getMetadata(String bookId);

  /// [getMetadata] now and again after every change of a detail, also of one
  /// that is stored apart from the book.
  Stream<BookMetadata?> watchMetadata(String bookId);

  /// Fills details a book still lacks, as one compare-and-set: [author] is
  /// stored only while the book's author is null or blank, [coverPath] (a path
  /// relative to the storage root) only while the book has no cover. A value
  /// the user or the import wrote meanwhile therefore always wins. Returns
  /// the fields that were written (empty when the book is gone or nothing was
  /// missing); never changes the title.
  ///
  /// [details] are the other values of the same candidate, so one call never
  /// mixes two editions; they need [source], the file or one plugin. The order
  /// of trust is user, file, plugin: a plugin fills only gaps, a file fills
  /// gaps and takes the place of a plugin's value, and a field the user set or
  /// cleared is never written. Author and cover are only ever filled when
  /// missing. Values are cleaned and bounded ([BookDetailLimits]); one that is
  /// not valid is left out.
  ///
  /// With [source] the origin of a filled author or cover is remembered too;
  /// without it that stays unknown, and [removePluginDetails] keeps it.
  ///
  /// [replacingPlugins] is for a candidate the user chose: first the values any
  /// plugin gave these fields are dropped, also where [details] has nothing to
  /// put there. Values of the user and the file stay, and author and cover are
  /// not affected.
  Future<Set<MissingDetail>> fillMissingDetails(
    String bookId, {
    String? author,
    String? coverPath,
    BookDetailValues? details,
    DetailSource? source,
    Set<MissingDetail> replacingPlugins = const {},
  });

  /// Removes every value the plugin [pluginId] filled, in all books and in one
  /// transaction; the fields are missing again. Values of the user, a file,
  /// another plugin or an unknown origin stay. Returns the cover paths no book
  /// uses any more; their files are the caller's to delete.
  Future<List<String>> removePluginDetails(String pluginId);

  /// How many books hold at least one value that the plugin [pluginId] filled
  /// (what [removePluginDetails] would touch); zero when it filled nothing.
  Future<int> countBooksWithPluginDetails(String pluginId);

  /// Writes the user's edit of a book's details in one transaction and
  /// returns the book as it is afterwards. Prefer `BookEditor.edit`, which
  /// also handles the cover file; this is the database half.
  ///
  /// [title] is trimmed and must not be empty (`invalidTitle`) or longer than
  /// [maxBookTitleLength] (`nameTooLong`). [author] and [coverPath] change only
  /// when given: a [FieldChange] with a null value clears the field (an
  /// author is also trimmed, and blank clears it; it may not be longer than
  /// [maxAuthorLength], `nameTooLong`). The other details work the same: a
  /// null, blank or empty value clears, one over [BookDetailLimits] is refused
  /// (`nameTooLong`), and so is a [releaseDate], [language] or [isbn] that is
  /// not one (`invalidDetail`). Every change except the title's is
  /// remembered as the user's own (see [editedByUser]), so
  /// [fillMissingDetails] never writes that field again. Throws
  /// [LibraryException] (`notFound`) for an unknown id or a folder; the
  /// library is then unchanged.
  Future<LibraryBook> updateBookDetails(
    String bookId, {
    String? title,
    FieldChange<String?>? author,
    FieldChange<String?>? coverPath,
    FieldChange<List<String>?>? narrators,
    FieldChange<BookSeries?>? series,
    FieldChange<String?>? description,
    FieldChange<String?>? publisher,
    FieldChange<String?>? releaseDate,
    FieldChange<String?>? language,
    FieldChange<String?>? isbn,
  });

  /// The details of [bookId] the user has edited or removed, which
  /// enrichment must not fill again. Empty for an unknown id.
  Future<Set<MissingDetail>> editedByUser(String bookId);
}

/// What [LibraryRepository.undoMove] needs to take a move back.
final class LibraryMoveUndo {
  const LibraryMoveUndo({
    required this.formerParents,
    required this.formerOrders,
    required this.movedInto,
    this.createdFolderId,
  });

  /// The folder each moved item was in (null is the root), by item id.
  final Map<String, String?> formerParents;

  /// The ids of every folder the move touched, in their order before it.
  final Map<String?, List<String>> formerOrders;

  /// Where the items went (null is the root).
  final String? movedInto;

  /// The folder the move created, or null.
  final String? createdFolderId;
}

/// One search result: the item and the names of the folders above it.
final class LibrarySearchHit {
  const LibrarySearchHit(this.item, this.folderPath);

  final LibraryItem item;

  /// Folder names from the top down to the item's parent; empty at the root.
  final List<String> folderPath;

  /// The folder path as shown ("Sci-fi / Classics"); empty at the root.
  String get pathLabel => folderPath.join(' / ');
}

/// The longest book title the edit path accepts, in characters.
const maxBookTitleLength = 300;

/// The longest author the edit path accepts, in characters.
const maxAuthorLength = 200;

/// A requested change of one optional field: [value] null clears it.
final class FieldChange<T> {
  const FieldChange(this.value);

  /// The new value, or null to clear the field.
  final T value;
}

/// The scope of a delete, from [LibraryRepository.deletionImpact].
final class DeletionImpact {
  const DeletionImpact({
    required this.exists,
    this.bookIds = const [],
    this.folderCount = 0,
    this.linkedBookCount = 0,
    this.textIds = const [],
  });

  /// Whether the item exists at all.
  final bool exists;

  /// Ids of every book that would go, ordered by id.
  final List<String> bookIds;

  /// Folders below the item that would go (the item itself is not counted).
  final int folderCount;

  /// How many of [bookIds] are linked: removed from the library, with the
  /// user's file left alone.
  final int linkedBookCount;

  /// Ids of the companion texts linked to [bookIds], ordered by id. They
  /// stay as unlinked texts unless the delete asks to remove them too.
  final List<String> textIds;

  /// Number of books that would go.
  int get bookCount => bookIds.length;

  /// How many of the books Golpo stored the audio files of.
  int get copiedBookCount => bookCount - linkedBookCount;
}
