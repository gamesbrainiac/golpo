/// Missing-file detection for the whole library.
library;

import 'dart:async';

import '../import/import_cancel_token.dart';
import '../library_repository.dart';
import '../models.dart';
import '../storage_root.dart';
import 'book_availability.dart';

/// How a [LibraryAvailability.scanAll] ended.
enum ScanOutcome {
  /// Every book was checked.
  completed,

  /// Stopped by the token or replaced by a newer scan. Batches checked before
  /// that stay applied.
  cancelled,
}

/// Tracks which books have missing files.
///
/// File existence is checked through a [FileExistenceChecker] (the app gives
/// it an isolate-backed one), so thousands of files never block the UI
/// isolate; only path strings cross the isolate boundary, never database
/// handles. Results live in memory: call [scanAll] after launch and
/// [checkBook] before opening a book, and listen to [changes] or [watchBook]
/// to show the state.
///
/// Safe next to imports and deletions: before a result is stored the book is
/// read again, and a result for a deleted book is dropped, as is one whose
/// file list changed meanwhile (a later check covers it). Books created after
/// a scan took its snapshot are simply not in that scan.
final class LibraryAvailability {
  /// [scanChecker] runs scans; [bookChecker] (default: the same checker) runs
  /// the single-book check, which can use a cheaper in-process checker.
  /// [batchFiles] is how many files go to the checker in one call.
  LibraryAvailability(
    this._repo,
    this._resolver, {
    required FileExistenceChecker scanChecker,
    FileExistenceChecker? bookChecker,
    this.batchFiles = 2000,
  }) : _scanChecker = scanChecker,
       _bookChecker = bookChecker ?? scanChecker;

  final LibraryRepository _repo;
  final StorageResolver _resolver;
  final FileExistenceChecker _scanChecker;
  final FileExistenceChecker _bookChecker;

  /// Files per checker call during a scan.
  final int batchFiles;

  final Map<String, BookAvailability> _known = {};
  final StreamController<Map<String, BookAvailability>> _changes =
      StreamController.broadcast(sync: true);
  ImportCancelToken? _activeScan;

  /// The latest known result of every checked book (an unmodifiable copy).
  /// A book that was never checked is absent: treat it as available.
  Map<String, BookAvailability> get current => Map.unmodifiable(_known);

  /// The latest result of [bookId], or null when it was never checked.
  BookAvailability? availabilityOf(String bookId) => _known[bookId];

  /// Emits [current] after every change in any result.
  Stream<Map<String, BookAvailability>> get changes => _changes.stream;

  /// The result of [bookId] now, then again whenever it changes (null while
  /// unknown or after the book was forgotten).
  Stream<BookAvailability?> watchBook(String bookId) async* {
    // Subscribe before reading, so a change in between is not lost.
    final events = StreamIterator(_changes.stream);
    var more = events.moveNext();
    var last = _known[bookId];
    yield last;
    try {
      while (await more) {
        final next = events.current[bookId];
        more = events.moveNext();
        if (next == last) continue;
        last = next;
        yield next;
      }
    } finally {
      await events.cancel();
    }
  }

  /// Forgets the result of [bookId] (call it after deleting the book).
  void forget(String bookId) {
    if (_known.remove(bookId) != null) _emit();
  }

  /// Checks every book of the library in batches. A scan that is already
  /// running is cancelled and replaced. Returns [ScanOutcome.cancelled] when
  /// [cancelToken] fires or a newer scan starts.
  Future<ScanOutcome> scanAll({ImportCancelToken? cancelToken}) async {
    _activeScan?.cancel();
    final own = ImportCancelToken();
    _activeScan = own;
    unawaited(cancelToken?.whenCancelled.then((_) => own.cancel()));
    try {
      final books = await _snapshot(own);
      if (books == null) return ScanOutcome.cancelled;
      final ids = {for (final b in books) b.book.id};
      final stale = _known.keys.where((id) => !ids.contains(id)).toList();
      stale.forEach(_known.remove);
      if (stale.isNotEmpty) _emit();
      var batch = <BookDetails>[];
      var files = 0;
      for (final details in books) {
        batch.add(details);
        files += details.files.length;
        if (files >= batchFiles) {
          if (!await _checkBatch(batch, _scanChecker, own)) {
            return ScanOutcome.cancelled;
          }
          batch = [];
          files = 0;
        }
      }
      if (batch.isNotEmpty && !await _checkBatch(batch, _scanChecker, own)) {
        return ScanOutcome.cancelled;
      }
      return own.isCancelled ? ScanOutcome.cancelled : ScanOutcome.completed;
    } finally {
      if (identical(_activeScan, own)) _activeScan = null;
    }
  }

  /// Checks one book now (cheap: use it before opening a book). Returns null
  /// when the book does not exist (any stored result is dropped). When the
  /// book changes during the check, the previous result is returned.
  Future<BookAvailability?> checkBook(
    String bookId, {
    ImportCancelToken? cancelToken,
  }) async {
    final details = await _repo.getBook(bookId);
    if (details == null) {
      forget(bookId);
      return null;
    }
    await _checkBatch([details], _bookChecker, cancelToken);
    return _known[bookId];
  }

  /// Reads every book (not folders); null when cancelled.
  Future<List<BookDetails>?> _snapshot(ImportCancelToken token) async {
    final result = <BookDetails>[];
    final pending = <String?>[null];
    while (pending.isNotEmpty) {
      final parent = pending.removeLast();
      if (token.isCancelled) return null;
      for (final item in await _repo.listChildren(parent)) {
        switch (item) {
          case LibraryFolder():
            pending.add(item.id);
          case LibraryBook():
            if (token.isCancelled) return null;
            final details = await _repo.getBook(item.id);
            if (details != null) result.add(details);
        }
      }
    }
    return token.isCancelled ? null : result;
  }

  /// Checks [books] with [checker] and stores the results that are still
  /// valid. False when cancelled.
  Future<bool> _checkBatch(
    List<BookDetails> books,
    FileExistenceChecker checker,
    ImportCancelToken? token,
  ) async {
    final absolute = <(String, int), String?>{};
    final toCheck = <String>{};
    for (final details in books) {
      for (final f in details.files) {
        final path = _resolver.tryResolveStored(
          bookFileStoredPath(details.book.id, f.relativePath),
        );
        absolute[(details.book.id, f.index)] = path;
        if (path != null) toCheck.add(path);
      }
    }
    final report = await checker.check(toCheck.toList(), cancelToken: token);
    if (report == null || (token?.isCancelled ?? false)) return false;
    var changed = false;
    for (final details in books) {
      final id = details.book.id;
      final fresh = await _repo.getBook(id);
      if (fresh == null) {
        changed = _known.remove(id) != null || changed;
        continue;
      }
      if (!_sameFiles(details.files, fresh.files)) continue;
      final missing = <int>[];
      for (final f in details.files) {
        final path = absolute[(id, f.index)];
        if (path == null || report.missing.contains(path)) missing.add(f.index);
      }
      missing.sort();
      final result = BookAvailability(
        bookId: id,
        fileCount: details.files.length,
        missingFileIndexes: missing,
      );
      if (_known[id] != result) {
        _known[id] = result;
        changed = true;
      }
    }
    if (changed) _emit();
    return true;
  }

  static bool _sameFiles(List<BookFile> a, List<BookFile> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].index != b[i].index || a[i].relativePath != b[i].relativePath) {
        return false;
      }
    }
    return true;
  }

  void _emit() {
    if (!_changes.isClosed) _changes.add(Map.unmodifiable(_known));
  }

  /// Cancels a running scan and closes [changes].
  Future<void> dispose() async {
    _activeScan?.cancel();
    await _changes.close();
  }
}
