/// Schema v7: the persistent download queue (add-search-and-downloads design
/// D8).
library;

import 'library_migration.dart';

/// Step 6 -> 7: creates `downloads`, `download_files` and two indexes.
/// Nothing existing is touched. `downloads.book_id` has no foreign key (the
/// library book of an audiobook entry does not exist until hand-off);
/// `downloads.target_book_id` cascades, so deleting the book a text entry is
/// for removes the entry and its files.
const LibraryMigrationStep m0007Downloads = LibraryMigrationStep(
  toVersion: 7,
  name: 'm0007_downloads',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "downloads" ("id" TEXT NOT NULL, "kind" TEXT NOT NULL, '
    '"book_id" TEXT NOT NULL UNIQUE, "target_book_id" TEXT NULL REFERENCES '
    'items (id) ON DELETE CASCADE, "plugin_id" TEXT NOT NULL, "item_id" TEXT '
    'NOT NULL, "title" TEXT NOT NULL, "author" TEXT NULL, "state" TEXT NOT '
    'NULL, "state_reason" TEXT NULL, "attention_fix" TEXT NULL, '
    '"queue_order" INTEGER NOT NULL, "cellular_once" INTEGER NOT NULL '
    'DEFAULT 0 CHECK ("cellular_once" IN (0, 1)), "encryption_scheme" TEXT '
    'NULL, "metadata_json" TEXT NULL, "enqueued_at" INTEGER NOT NULL, '
    '"updated_at" INTEGER NOT NULL, "finished_at" INTEGER NULL, PRIMARY KEY '
    '("id"), CHECK ("kind" = \'text\' OR "target_book_id" IS NULL))',
  );
  await db.execute(
    'CREATE TABLE "download_files" ("entry_id" TEXT NOT NULL REFERENCES '
    'downloads (id) ON DELETE CASCADE, "ordinal" INTEGER NOT NULL '
    'CHECK("ordinal" >= 0), "state" TEXT NOT NULL, "size_bytes" INTEGER NOT '
    'NULL CHECK("size_bytes" >= 0), "sha256" TEXT NULL, "mime_type" TEXT NOT '
    'NULL, "bytes_done" INTEGER NOT NULL DEFAULT 0 CHECK("bytes_done" >= 0), '
    '"etag" TEXT NULL, "last_modified" TEXT NULL, "attempts" INTEGER NOT NULL '
    'DEFAULT 0, "error_code" TEXT NULL, "updated_at" INTEGER NOT NULL, '
    'PRIMARY KEY ("entry_id", "ordinal"))',
  );
  await db.execute(
    'CREATE INDEX downloads_queue_order ON downloads (queue_order)',
  );
  await db.execute(
    'CREATE INDEX downloads_plugin_item ON downloads (plugin_id, item_id)',
  );
}
