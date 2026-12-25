/// [PlayQueueStore] on the library's `play_queue` table.
library;

import '../../library/db/library_database.dart';
import '../play_queue_store.dart';

/// Keeps the queue in `play_queue` (schema v8). The table is device-local: no
/// backup section reads it, so a backup never holds it and an import never
/// writes it. Deleting a book removes its row (foreign key, cascade).
final class DriftPlayQueueStore implements PlayQueueStore {
  /// Creates the store on [_db].
  DriftPlayQueueStore(this._db);

  final LibraryDatabase _db;

  @override
  Future<List<String>> load() => _db.transaction(() async {
    // A row whose book is gone (foreign keys off in a repaired file, say) is
    // dropped here, not handed to the queue.
    await _db.customStatement(
      'DELETE FROM play_queue WHERE book_id NOT IN (SELECT id FROM items)',
    );
    final rows = await _db
        .customSelect('SELECT book_id FROM play_queue ORDER BY position')
        .get();
    return [for (final r in rows) r.read<String>('book_id')];
  });

  @override
  Future<void> save(List<String> ids) => _db.transaction(() async {
    await _db.customStatement('DELETE FROM play_queue');
    var position = 0;
    for (final id in ids.toSet()) {
      await _db.customStatement(
        'INSERT INTO play_queue (book_id, position) SELECT ?, ? WHERE EXISTS '
        '(SELECT 1 FROM items WHERE id = ?)',
        [id, position, id],
      );
      position++;
    }
  });
}
