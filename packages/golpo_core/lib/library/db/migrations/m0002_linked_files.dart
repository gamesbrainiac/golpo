/// Schema v2: linked files (add-library design L4).
library;

import 'library_migration.dart';

/// Step 1 -> 2: `book_parts` gains `document_uri`, `grant_uri`,
/// `display_name` and `modified_at_ms`, and `linked_grants` is created.
///
/// `book_parts` is rebuilt (create, copy, drop, rename, recreate the index)
/// so its column order matches a new v2 database. Every existing part keeps
/// its row with the four new columns null, which means "copied".
const LibraryMigrationStep m0002LinkedFiles = LibraryMigrationStep(
  toVersion: 2,
  name: 'm0002_linked_files',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "book_parts_new" ("id" TEXT NOT NULL, "book_id" TEXT NOT '
    'NULL REFERENCES items (id) ON DELETE CASCADE, "part_index" INTEGER NOT '
    'NULL, "relative_path" TEXT NOT NULL, "duration_ms" INTEGER NOT NULL '
    'DEFAULT 0, "size_bytes" INTEGER NOT NULL DEFAULT 0, "document_uri" TEXT '
    'NULL, "grant_uri" TEXT NULL, "display_name" TEXT NULL, '
    '"modified_at_ms" INTEGER NULL, PRIMARY KEY ("id"), '
    'UNIQUE ("book_id", "part_index"))',
  );
  await db.execute(
    'INSERT INTO book_parts_new (id, book_id, part_index, relative_path, '
    'duration_ms, size_bytes) SELECT id, book_id, part_index, relative_path, '
    'duration_ms, size_bytes FROM book_parts',
  );
  await db.execute('DROP TABLE book_parts');
  await db.execute('ALTER TABLE book_parts_new RENAME TO book_parts');
  await db.execute(
    'CREATE INDEX book_parts_book_order ON book_parts (book_id, part_index)',
  );
  await db.execute(
    'CREATE TABLE "linked_grants" ("uri" TEXT NOT NULL, "kind" TEXT NOT NULL '
    "CHECK(\"kind\" IN ('document', 'tree')), \"taken_at\" INTEGER NOT NULL, "
    'PRIMARY KEY ("uri"))',
  );
}
