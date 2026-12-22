/// An in-memory [BookSource] for tests.
library;

import 'dart:async';

import '../book_source.dart';
import '../playback_state.dart';

/// Serves books added with [add]. Lets a test change which files are
/// available (simulating a download) with [setAvailable], report download
/// progress with [reportProgress] and stop a download with [failDownload].
final class FakeBookSource implements BookSource {
  final Map<String, PlayableBook> _books = {};
  final Map<String, Set<int>> _available = {};
  final Map<String, Set<int>> _missing = {};
  final Map<String, Object> _failed = {};
  final Map<String, int> _watchers = {};
  final _changes = StreamController<_Change>.broadcast(sync: true);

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
    _changes.add(_Change(bookId, Set.of(indexes)));
  }

  /// Re-emits the unchanged available files of [bookId]: the download made
  /// progress without completing a file.
  void reportProgress(String bookId) =>
      _changes.add(_Change(bookId, Set.of(_available[bookId] ?? const {})));

  /// Stops the download of [bookId]: every watcher gets [error] and closes,
  /// and later watchers get it after the current set until [clearFailure].
  void failDownload(String bookId, Object error) {
    _failed[bookId] = error;
    _changes.add(_Change(bookId, null, error));
  }

  /// Lets new watchers of [bookId] run normally again (a restarted
  /// download).
  void clearFailure(String bookId) => _failed.remove(bookId);

  /// How many [watchAvailableFiles] streams of [bookId] are listened to.
  int watchers(String bookId) => _watchers[bookId] ?? 0;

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
  Stream<Set<int>> watchAvailableFiles(String bookId) {
    StreamSubscription<_Change>? changes;
    var listening = false;
    late final StreamController<Set<int>> out;
    void stop() {
      if (listening) {
        listening = false;
        _watchers[bookId] = watchers(bookId) - 1;
      }
      unawaited(changes?.cancel());
      changes = null;
    }

    out = StreamController<Set<int>>(
      onListen: () {
        listening = true;
        _watchers[bookId] = watchers(bookId) + 1;
        out.add(Set.of(_available[bookId] ?? const {}));
        final failed = _failed[bookId];
        if (failed != null) {
          out.addError(failed);
          stop();
          unawaited(out.close());
          return;
        }
        changes = _changes.stream.where((c) => c.bookId == bookId).listen((c) {
          final error = c.error;
          if (error == null) {
            out.add(c.files!);
            return;
          }
          out.addError(error);
          stop();
          unawaited(out.close());
        });
      },
      onCancel: stop,
    );
    return out.stream;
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

final class _Change {
  _Change(this.bookId, this.files, [this.error]);

  final String bookId;
  final Set<int>? files;
  final Object? error;
}
