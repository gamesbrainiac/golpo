/// The explicit play queue: books the user lined up to play next.
library;

import 'dart:async';

import 'play_queue_store.dart';

/// An ordered list of book ids the engine plays, head first, when a book ends
/// and auto-play is on; it takes precedence over the folder's next book.
///
/// Kept across restarts when given a [PlayQueueStore] (owner decision of
/// 2026-12-25, task PLY-315): [restore] loads it at start and every change
/// (add, move, remove, clear, take) is saved, one transaction per change, in
/// order. With no store it lives in memory only. A book appears at most once;
/// adding it again moves nothing.
final class PlayQueue {
  /// Creates a queue; [store] keeps it across restarts (none: memory only).
  PlayQueue({this._store});

  final PlayQueueStore? _store;
  Future<void> _saving = Future.value();
  bool _restored = false;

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

  /// Loads the stored queue (call once at start). Entries added before the
  /// call stay, after the stored ones, and are saved with them; nothing is
  /// saved until it has succeeded. When the store cannot be read the queue
  /// stays in memory for this run and the stored one is left alone.
  Future<void> restore() async {
    final store = _store;
    if (store == null) return;
    final List<String> stored;
    try {
      stored = await store.load();
    } on Object {
      return; // unreadable: this run keeps the queue in memory only
    }
    _restored = true;
    final merged = {...stored, ..._ids}.toList();
    final changed = merged.length != stored.length;
    _ids
      ..clear()
      ..addAll(merged);
    if (merged.isNotEmpty) _changes.add(ids);
    if (changed) _persist();
  }

  /// Completes when every change so far is saved (never throws: a failed save
  /// leaves the stored queue as it was and the next change saves again).
  Future<void> get saved => _saving;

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
    _persist();
  }

  void _persist() {
    final store = _store;
    // Before the restore a change is held back: saving it would overwrite the
    // stored queue the restore is about to read.
    if (store == null || !_restored) return;
    final snapshot = ids;
    _saving = _saving
        .then((_) => store.save(snapshot))
        .catchError((Object _) {});
  }
}
