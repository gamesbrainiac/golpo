/// The bookmark model shared by the store and the service.
library;

/// Whether the user made a bookmark or the app did.
enum BookmarkKind {
  /// Added by the user (or an automatic one the user gave a note).
  manual,

  /// Added by the app on play or before a long skip; pruned per book.
  automatic,
}

/// Why a bookmark operation failed.
enum BookmarkFailure {
  /// The book does not exist (or was deleted).
  unknownBook,

  /// The bookmark does not exist.
  notFound,

  /// The position is negative.
  invalidPosition,

  /// The note is longer than `BookmarkService.maxNoteLength`.
  noteTooLong,

  /// A bookmark with that id already exists (restore).
  idTaken,

  /// The storage failed; the message is for logs only.
  storageFailed,
}

/// A bookmark operation failed. Never a raw database error.
final class BookmarkException implements Exception {
  /// Creates an exception of kind [failure].
  const BookmarkException(this.failure, this.message);

  /// What went wrong.
  final BookmarkFailure failure;

  /// Detail for logs.
  final String message;

  @override
  String toString() => 'BookmarkException(${failure.name}): $message';
}

/// A saved position in a book.
final class Bookmark {
  /// Creates a bookmark.
  const Bookmark({
    required this.id,
    required this.bookId,
    required this.positionMs,
    required this.createdAt,
    required this.kind,
    this.note,
  });

  /// Stable id, never reused after a delete.
  final int id;

  /// The book it belongs to.
  final String bookId;

  /// Milliseconds from the start of the book (the unit of the progress
  /// store). May exceed the book's duration after a file change.
  final int positionMs;

  /// When it was made, from the injected clock.
  final DateTime createdAt;

  /// Manual or automatic.
  final BookmarkKind kind;

  /// The note, or null; never an empty text.
  final String? note;

  /// Whether the user made it.
  bool get isManual => kind == BookmarkKind.manual;

  @override
  bool operator ==(Object other) =>
      other is Bookmark &&
      other.id == id &&
      other.bookId == bookId &&
      other.positionMs == positionMs &&
      other.createdAt.millisecondsSinceEpoch ==
          createdAt.millisecondsSinceEpoch &&
      other.kind == kind &&
      other.note == note;

  @override
  int get hashCode => Object.hash(
    id,
    bookId,
    positionMs,
    createdAt.millisecondsSinceEpoch,
    kind,
    note,
  );

  @override
  String toString() =>
      'Bookmark($id, $bookId, ${positionMs}ms, ${kind.name}, $note)';
}

/// The answer to adding a bookmark.
final class BookmarkAdded {
  /// Creates the answer.
  const BookmarkAdded(this.bookmark, {required this.created});

  /// The new bookmark, or the existing one when [created] is false.
  final Bookmark bookmark;

  /// False when a bookmark in the same second already existed and nothing was
  /// written.
  final bool created;
}
