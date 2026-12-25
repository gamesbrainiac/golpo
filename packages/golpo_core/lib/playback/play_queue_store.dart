/// Where the play queue is kept across restarts.
library;

/// Durable storage of the play queue's book ids, head first. [PlayQueue]
/// talks to this interface so it stays testable in memory.
abstract interface class PlayQueueStore {
  /// The stored ids, head first, without ids of books that no longer exist.
  Future<List<String>> load();

  /// Replaces the stored queue with [ids] (head first) in one transaction:
  /// the new queue is stored whole or the old one stays. Ids of books that no
  /// longer exist and repeated ids are left out.
  Future<void> save(List<String> ids);
}

/// A [PlayQueueStore] in memory, for tests and for runs with no database.
final class InMemoryPlayQueueStore implements PlayQueueStore {
  /// Creates the store holding [ids].
  InMemoryPlayQueueStore([Iterable<String> ids = const []])
    : _ids = List.of(ids);

  List<String> _ids;

  /// How many times [save] ran.
  int saves = 0;

  @override
  Future<List<String>> load() async => List.of(_ids);

  @override
  Future<void> save(List<String> ids) async {
    saves++;
    _ids = ids.toSet().toList();
  }
}
