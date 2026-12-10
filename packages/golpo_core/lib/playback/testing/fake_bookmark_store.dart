/// An in-memory [BookmarkStore].
library;

import 'dart:async';

import '../bookmark.dart';
import '../bookmark_store.dart';

/// A [BookmarkStore] in memory that behaves like the Drift one.
///
/// Books must be known ([addBook]) before they take bookmarks, and
/// [removeBook] stands in for deleting the book (it drops its bookmarks).
final class FakeBookmarkStore implements BookmarkStore {
  /// Creates a store that knows [bookIds].
  FakeBookmarkStore([Iterable<String> bookIds = const []])
    : _books = {...bookIds};

  final Set<String> _books;
  final Map<int, Bookmark> _rows = {};
  final StreamController<void> _changes = StreamController.broadcast(
    sync: true,
  );
  int _nextId = 1;

  /// Makes [bookId] an existing book.
  void addBook(String bookId) => _books.add(bookId);

  /// Deletes the book and its bookmarks, like the library cascade.
  void removeBook(String bookId) {
    _books.remove(bookId);
    _rows.removeWhere((_, b) => b.bookId == bookId);
    _changes.add(null);
  }

  /// A store over the same data, as a restarted process reads it.
  FakeBookmarkStore reopened() => FakeBookmarkStore(_books)
    .._rows.addAll(_rows)
    .._nextId = _nextId;

  Bookmark _utc(Bookmark b) => Bookmark(
    id: b.id,
    bookId: b.bookId,
    positionMs: b.positionMs,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      b.createdAt.millisecondsSinceEpoch,
      isUtc: true,
    ),
    kind: b.kind,
    note: b.note,
  );

  static int _byPosition(Bookmark a, Bookmark b) {
    final c = a.positionMs.compareTo(b.positionMs);
    return c != 0 ? c : a.id.compareTo(b.id);
  }

  static int _byAge(Bookmark a, Bookmark b) {
    final c = a.createdAt.compareTo(b.createdAt);
    return c != 0 ? c : a.id.compareTo(b.id);
  }

  void _need(String bookId) {
    if (!_books.contains(bookId)) {
      throw BookmarkException(BookmarkFailure.unknownBook, 'No book $bookId');
    }
  }

  @override
  Future<Bookmark> insert({
    required String bookId,
    required int positionMs,
    required DateTime createdAt,
    required BookmarkKind kind,
    String? note,
  }) async {
    _need(bookId);
    final row = _utc(
      Bookmark(
        id: _nextId++,
        bookId: bookId,
        positionMs: positionMs,
        createdAt: createdAt,
        kind: kind,
        note: note,
      ),
    );
    _rows[row.id] = row;
    _changes.add(null);
    return row;
  }

  @override
  Future<void> restore(Bookmark bookmark) async {
    _need(bookmark.bookId);
    if (_rows.containsKey(bookmark.id)) {
      throw BookmarkException(
        BookmarkFailure.idTaken,
        'Bookmark ${bookmark.id} exists',
      );
    }
    _rows[bookmark.id] = _utc(bookmark);
    if (bookmark.id >= _nextId) _nextId = bookmark.id + 1;
    _changes.add(null);
  }

  @override
  Future<Bookmark?> get(int id) async => _rows[id];

  @override
  Future<Bookmark?> update(
    int id, {
    required String? note,
    required BookmarkKind kind,
  }) async {
    final b = _rows[id];
    if (b == null) return null;
    final next = Bookmark(
      id: b.id,
      bookId: b.bookId,
      positionMs: b.positionMs,
      createdAt: b.createdAt,
      kind: kind,
      note: note,
    );
    _rows[id] = next;
    _changes.add(null);
    return next;
  }

  @override
  Future<bool> delete(int id) async {
    final had = _rows.remove(id) != null;
    if (had) _changes.add(null);
    return had;
  }

  List<Bookmark> _list(String bookId) =>
      _rows.values.where((b) => b.bookId == bookId).toList()..sort(_byPosition);

  @override
  Future<List<Bookmark>> list(String bookId) async => _list(bookId);

  @override
  Stream<List<Bookmark>> watch(String bookId) {
    late StreamController<List<Bookmark>> controller;
    StreamSubscription<void>? sub;
    List<Bookmark>? last;
    void emit() {
      final now = _list(bookId);
      final previous = last;
      if (previous != null &&
          previous.length == now.length &&
          Iterable<int>.generate(now.length)
              .every((i) => previous[i] == now[i])) {
        return;
      }
      last = now;
      controller.add(now);
    }

    controller = StreamController(
      onListen: () {
        sub = _changes.stream.listen((_) => emit());
        emit();
      },
      onCancel: () async {
        await sub?.cancel();
        unawaited(controller.close());
      },
    );
    return controller.stream;
  }

  @override
  Future<int> count(String bookId, {BookmarkKind? kind}) async =>
      _list(bookId).where((b) => kind == null || b.kind == kind).length;

  @override
  Future<List<Bookmark>> inRange(String bookId, int fromMs, int toMs) async => [
    for (final b in _list(bookId))
      if (b.positionMs >= fromMs && b.positionMs < toMs) b,
  ];

  @override
  Future<List<Bookmark>> oldestAutomatic(
    String bookId, {
    required int limit,
  }) async =>
      (_list(bookId).where((b) => b.kind == BookmarkKind.automatic).toList()
            ..sort(_byAge))
          .take(limit)
          .toList();
}
