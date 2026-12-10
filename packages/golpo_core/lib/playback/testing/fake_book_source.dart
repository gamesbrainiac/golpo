/// An in-memory [BookSource] for tests.
library;

import 'dart:async';

import '../book_source.dart';
import '../playback_state.dart';

/// Serves books added with [add]. Lets a test change which files are
/// available (simulating a download) with [setAvailable].
final class FakeBookSource implements BookSource {
  final Map<String, PlayableBook> _books = {};
  final Map<String, Set<int>> _available = {};
  final Map<String, Set<int>> _missing = {};
  final _changes = StreamController<(String, Set<int>)>.broadcast(sync: true);

  /// Book ids of the top-level folder in display order; drives [nextBookId].
  final List<String> order = [];

  /// Book ids of other folders (by any folder key) in display order.
  final Map<String, List<String>> _folders = {};

  /// Closes the watcher streams.
  Future<void> dispose() => _changes.close();

  /// Adds [book] at the end of [order], or of the folder named [folder] when
  /// given (books of different folders never follow each other in
  /// [nextBookId]). [available] defaults to every file.
  void add(PlayableBook book, {Set<int>? available, String? folder}) {
    _books[book.id] = book;
    (folder == null ? order : _folders.putIfAbsent(folder, () => [])).add(
      book.id,
    );
    _available[book.id] = available ?? {for (final f in book.files) f.index};
  }

  /// Makes [open] fail with `missingFiles` for these file indexes.
  void markMissing(String bookId, Set<int> indexes) =>
      _missing[bookId] = indexes;

  /// Changes the available files of [bookId] and notifies watchers.
  void setAvailable(String bookId, Set<int> indexes) {
    _available[bookId] = Set.of(indexes);
    _changes.add((bookId, Set.of(indexes)));
  }

  @override
  Future<PlayableBook> open(String bookId) async {
    final book = _books[bookId];
    if (book == null) {
      throw BookSourceException(BookSourceFailure.unknownBook, bookId);
    }
    if (book.files.isEmpty) {
      throw BookSourceException(BookSourceFailure.noFiles, bookId);
    }
    final missing = _missing[bookId];
    if (missing != null && missing.isNotEmpty) {
      throw BookSourceException(
        BookSourceFailure.missingFiles,
        bookId,
        missingIndexes: missing.toList()..sort(),
        missingNames: [
          for (final i in missing.toList()..sort())
            if (i < book.files.length) fileDisplayName(book.files[i].location),
        ],
        fileCount: book.files.length,
      );
    }
    return book;
  }

  @override
  Stream<Set<int>> watchAvailableFiles(String bookId) async* {
    yield Set.of(_available[bookId] ?? const {});
    yield* _changes.stream.where((c) => c.$1 == bookId).map((c) => c.$2);
  }

  @override
  Future<String?> nextBookId(String bookId) async {
    for (final books in [order, ..._folders.values]) {
      final at = books.indexOf(bookId);
      if (at >= 0) return at + 1 < books.length ? books[at + 1] : null;
    }
    return null;
  }
}
