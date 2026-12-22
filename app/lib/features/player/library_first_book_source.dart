import 'dart:async';

import 'package:golpo_core/golpo_core.dart';

/// The player's [BookSource]: the library first, a download second (add-
/// search-and-downloads task 3.21).
///
/// An ordinary library book takes exactly the library's own path, with no
/// extra query or async gap: [open] asks the library, and only when the
/// library does not know the book is it asked of [downloads] (a book still
/// downloading, which plays from its staging folder). The owner that
/// answered [open] also answers [watchAvailableFiles] for that book, so the
/// watch needs no further lookup. After the library commits a downloaded
/// book it answers [open] itself, which is how the player moves onto the
/// library copy (`PlaybackEngine.replaceSource`).
final class LibraryFirstBookSource implements BookSource {
  LibraryFirstBookSource({required this._library, required this._downloads});

  final BookSource _library;
  final DownloadBookSource _downloads;
  final Map<String, BookSource> _owner = {};

  @override
  Future<PlayableBook> open(String bookId) async {
    try {
      final book = await _library.open(bookId);
      _owner[bookId] = _library;
      return book;
    } on BookSourceException catch (e) {
      if (e.failure != BookSourceFailure.unknownBook) {
        _owner[bookId] = _library;
        rethrow;
      }
    }
    final book = await _downloads.open(bookId);
    _owner[bookId] = _downloads;
    return book;
  }

  @override
  Stream<Set<int>> watchAvailableFiles(String bookId) =>
      (_owner[bookId] ?? _library).watchAvailableFiles(bookId);

  @override
  Future<String?> nextBookId(String bookId) => _library.nextBookId(bookId);

  /// Ends the download watches.
  Future<void> dispose() => _downloads.dispose();
}
