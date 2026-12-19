/// The explicit play queue: books the user lined up to play next.
library;

import 'dart:async';

/// An ordered list of book ids the engine plays, head first, when a book ends
/// and auto-play is on; it takes precedence over the folder's next book.
///
/// Held in memory only: the spec asks for add, reorder and clear, and names no
/// persistence, so a queue does not survive an app restart (judgement call of
/// task PLY-110). A book appears at most once; adding it again moves nothing.
final class PlayQueue {
  final List<String> _ids = [];
  final _changes = StreamController<List<String>>.broadcast(sync: true);

  /// The queued book ids, head first (a copy).
  List<String> get ids => List.unmodifiable(_ids);

  /// Whether nothing is queued.
  bool get isEmpty => _ids.isEmpty;

  /// The head of the queue, or null when it is empty.
  String? get head => _ids.isEmpty ? null : _ids.first;

  /// Emits the new [ids] after every change.
  Stream<List<String>> get changes => _changes.stream;

  /// Appends [bookId]; a no-op when it is already queued.
  void add(String bookId) {
    if (_ids.contains(bookId)) return;
    _ids.add(bookId);
    _notify();
  }

  /// Removes [bookId]; a no-op when it is not queued.
  void remove(String bookId) {
    if (_ids.remove(bookId)) _notify();
  }

  /// Moves the entry at [from] to position [to] (both indexes of the list
  /// before the move); out-of-range indexes throw a [RangeError].
  void move(int from, int to) {
    RangeError.checkValidIndex(from, _ids, 'from');
    RangeError.checkValidIndex(to, _ids, 'to');
    if (from == to) return;
    _ids.insert(to, _ids.removeAt(from));
    _notify();
  }

  /// Removes every entry.
  void clear() {
    if (_ids.isEmpty) return;
    _ids.clear();
    _notify();
  }

  /// Removes and returns the head, or null when the queue is empty.
  String? takeNext() {
    if (_ids.isEmpty) return null;
    final id = _ids.removeAt(0);
    _notify();
    return id;
  }

  /// Closes [changes].
  Future<void> dispose() => _changes.close();

  void _notify() {
    if (!_changes.isClosed) _changes.add(ids);
  }
}
