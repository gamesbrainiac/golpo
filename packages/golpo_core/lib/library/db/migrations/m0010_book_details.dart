/// Schema v10: the details of a book and where each came from
/// (complete-book-details design D1).
library;

import 'library_migration.dart';

/// Step 9 -> 10: creates `book_details`, empty. Nothing existing is touched:
/// author and cover stay in `items`, and those that are there already have no
/// row, so where they came from is unknown and nothing replaces or removes
/// them. `book_id` cascades, so deleting a book removes its details. The rows
/// travel in a backup with their book.
const LibraryMigrationStep m0010BookDetails = LibraryMigrationStep(
  toVersion: 10,
  name: 'm0010_book_details',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "book_details" ("book_id" TEXT NOT NULL REFERENCES items '
    '(id) ON DELETE CASCADE, "field" TEXT NOT NULL, "value" TEXT NULL, '
    '"origin" TEXT NOT NULL CHECK("origin" IN (\'user\', \'file\', '
    '\'plugin\')), "plugin_id" TEXT NULL, PRIMARY KEY ("book_id", "field"), '
    'CHECK (("origin" = \'plugin\') = ("plugin_id" IS NOT NULL)), '
    'CHECK ("value" IS NOT NULL OR "origin" = \'user\'))',
  );
}
