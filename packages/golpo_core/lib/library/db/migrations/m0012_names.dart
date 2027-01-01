/// Schema v12: the people and places found in the chapters heard, and the same
/// joined into one list (add-book-summaries design D20).
library;

import 'library_migration.dart';

/// Step 11 -> 12: creates `chapter_names` and `joined_names`, both empty.
/// Nothing existing is touched: a chapter summarised before gets its names
/// when they are asked for. `book_id` cascades in both. They are not in a
/// backup, because they can be made again.
const LibraryMigrationStep m0012Names = LibraryMigrationStep(
  toVersion: 12,
  name: 'm0012_names',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "chapter_names" ("book_id" TEXT NOT NULL REFERENCES items '
    '(id) ON DELETE CASCADE, "text_chapter" INTEGER NOT NULL '
    'CHECK("text_chapter" >= 0), "audio_chapter" INTEGER NOT NULL '
    'CHECK("audio_chapter" >= 0), "block_end" INTEGER NOT NULL '
    'CHECK("block_end" >= 0), "model" TEXT NOT NULL, "fingerprint" TEXT NOT '
    'NULL, "body" TEXT NOT NULL, "created_at" INTEGER NOT NULL, '
    'PRIMARY KEY ("book_id", "text_chapter"))',
  );
  await db.execute(
    'CREATE TABLE "joined_names" ("book_id" TEXT NOT NULL REFERENCES items '
    '(id) ON DELETE CASCADE, "model" TEXT NOT NULL, "fingerprint" TEXT NOT '
    'NULL, "body" TEXT NOT NULL, "created_at" INTEGER NOT NULL, '
    'PRIMARY KEY ("book_id"))',
  );
}
