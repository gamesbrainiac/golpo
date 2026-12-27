/// Schema v9: places found by listening (locate-by-listening design D7).
library;

import 'library_migration.dart';

/// Step 8 -> 9: creates `text_heard_points`, the automatic correction points,
/// with the columns and key of `text_correction_points`. Nothing existing is
/// touched. `book_id` cascades, so deleting a book removes its points. The
/// table is device-local and in no backup.
const LibraryMigrationStep m0009HeardPoints = LibraryMigrationStep(
  toVersion: 9,
  name: 'm0009_heard_points',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "text_heard_points" ("book_id" TEXT NOT NULL REFERENCES '
    'items (id) ON DELETE CASCADE, "audio_chapter_id" TEXT NOT NULL, '
    '"audio_ms" INTEGER NOT NULL CHECK("audio_ms" >= 0), "text_block" '
    'INTEGER NOT NULL CHECK("text_block" >= 0), "word_offset" INTEGER NOT '
    'NULL CHECK("word_offset" >= 0), "created_at" INTEGER NOT NULL, PRIMARY '
    'KEY ("book_id", "audio_chapter_id", "audio_ms"))',
  );
}
