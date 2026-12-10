/// The seam between the library and playback.
library;

/// How a [BookLauncher] request ended.
enum BookLaunchResult {
  /// The player now has the book (and plays it).
  opened,

  /// Every file of the book is missing, so the player did not open it.
  missingFiles,

  /// There is no book with this id (for example it was just deleted).
  notFound,
}

/// What the library asks of the player. The library knows only this
/// interface; the playback feature implements it over its engine
/// (add-playback task 3.12), and tests use `FakeBookLauncher`.
///
/// The library checks a book's files before it asks (a book that is missing
/// altogether gets the recovery choices instead of a launch), and an
/// implementation answers [BookLaunchResult.missingFiles] when it finds the
/// same thing later. A partly missing book is opened: the player skips or
/// retries the absent parts.
abstract interface class BookLauncher {
  /// Opens [bookId] at its saved position and plays it (a tap on a row).
  Future<BookLaunchResult> open(String bookId);

  /// Plays [bookId] again from where it stopped (the continue action):
  /// when the book is already loaded only playback starts, otherwise it is
  /// opened like [open].
  Future<BookLaunchResult> resume(String bookId);

  /// Stops [bookId] and releases it if it is the loaded book; does nothing
  /// otherwise. Called before a book is deleted.
  Future<void> unload(String bookId);
}
