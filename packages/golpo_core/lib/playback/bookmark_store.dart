/// Persistence of bookmarks. Rules live in `BookmarkService`.
library;

import 'bookmark.dart';

/// Raw bookmark storage. Every implementation:
///
/// - throws only [BookmarkException], never a database error;
/// - lists a book's bookmarks by position, then id;
/// - drops a book's bookmarks when the book is deleted;
/// - never reuses an id.
abstract interface class BookmarkStore {
  /// Inserts a bookmark and returns it with its new id. Throws
  /// [BookmarkFailure.unknownBook] when [bookId] does not exist.
  Future<Bookmark> insert({
    required String bookId,
    required int positionMs,
    required DateTime createdAt,
    required BookmarkKind kind,
    String? note,
  });

  /// Inserts [bookmark] with its own id and created time (undo of a delete).
  /// Throws [BookmarkFailure.idTaken] or [BookmarkFailure.unknownBook].
  Future<void> restore(Bookmark bookmark);

  /// The bookmark [id], or null.
  Future<Bookmark?> get(int id);

  /// Sets note and kind of [id]; returns the stored bookmark, or null when it
  /// does not exist.
  Future<Bookmark?> update(
    int id, {
    required String? note,
    required BookmarkKind kind,
  });

  /// Deletes [id]; false when it did not exist.
  Future<bool> delete(int id);

  /// The bookmarks of [bookId] by position, then id.
  Future<List<Bookmark>> list(String bookId);

  /// The list now, then again after every change (including the book being
  /// deleted), without repeating an unchanged list.
  Stream<List<Bookmark>> watch(String bookId);

  /// How many bookmarks [bookId] has, of [kind] when given.
  Future<int> count(String bookId, {BookmarkKind? kind});

  /// The bookmarks of [bookId] with a position in `[fromMs, toMs)`, by
  /// position then id.
  Future<List<Bookmark>> inRange(String bookId, int fromMs, int toMs);

  /// The [limit] oldest automatic bookmarks of [bookId] (by created time,
  /// then id), oldest first: what the automatic bookmark cap prunes.
  Future<List<Bookmark>> oldestAutomatic(String bookId, {required int limit});
}
