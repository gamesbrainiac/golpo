/// Schema v8: the play queue kept across restarts (add-playback task 3.15).
library;

import 'library_migration.dart';

/// Step 7 -> 8: creates `play_queue` (a queued book and its position). Nothing
/// existing is touched. `book_id` cascades, so deleting a book removes its
/// queue entry; `position` is unique so the order is never ambiguous. The
/// table is device-local and in no backup.
const LibraryMigrationStep m0008PlayQueue = LibraryMigrationStep(
  toVersion: 8,
  name: 'm0008_play_queue',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "play_queue" ("book_id" TEXT NOT NULL REFERENCES items (id) '
    'ON DELETE CASCADE, "position" INTEGER NOT NULL UNIQUE, PRIMARY KEY '
    '("book_id"))',
  );
}
