/// Schema v5: companion text links (add-companion-texts design D1, D16).
library;

import 'library_migration.dart';

/// Step 4 -> 5: creates `companion_texts`, `text_chapter_matches`,
/// `text_reading_positions` and `text_correction_points` and one index.
/// Nothing existing is touched. Deleting a book cascades to matches,
/// positions and correction points and sets `companion_texts.book_id` to
/// NULL, so the text becomes an unlinked text (design D12).
const LibraryMigrationStep m0005CompanionTexts = LibraryMigrationStep(
  toVersion: 5,
  name: 'm0005_companion_texts',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "companion_texts" ("id" TEXT NOT NULL, "book_id" TEXT NULL '
    'UNIQUE REFERENCES items (id) ON DELETE SET NULL, "format" TEXT NOT NULL '
    'CHECK("format" IN (\'epub\', \'mobi\', \'txt\')), "title" TEXT NOT NULL, '
    '"authors" TEXT NOT NULL DEFAULT \'\', "language" TEXT NULL, '
    '"source_kind" TEXT NOT NULL CHECK("source_kind" IN (\'device\', '
    '\'plugin\')), "plugin_id" TEXT NULL, "plugin_item_id" TEXT NULL, '
    '"size" INTEGER NOT NULL CHECK("size" >= 0), "sha256" TEXT NOT NULL, '
    '"converted_version" INTEGER NOT NULL, "whole_book_estimate" INTEGER NOT '
    'NULL DEFAULT 0 CHECK ("whole_book_estimate" IN (0, 1)), "imported_at" '
    'INTEGER NOT NULL, PRIMARY KEY ("id"))',
  );
  await db.execute(
    'CREATE TABLE "text_chapter_matches" ("book_id" TEXT NOT NULL REFERENCES '
    'items (id) ON DELETE CASCADE, "audio_chapter_index" INTEGER NOT NULL '
    'CHECK("audio_chapter_index" >= 0), "text_chapter_index" INTEGER NULL '
    'CHECK("text_chapter_index" IS NULL OR "text_chapter_index" >= 0), '
    '"origin" TEXT NOT NULL CHECK("origin" IN (\'auto\', \'manual\')), '
    '"confidence" REAL NOT NULL CHECK("confidence" BETWEEN 0 AND 1), '
    'PRIMARY KEY ("book_id", "audio_chapter_index"))',
  );
  await db.execute(
    'CREATE TABLE "text_reading_positions" ("book_id" TEXT NOT NULL '
    'REFERENCES items (id) ON DELETE CASCADE, "text_chapter" INTEGER NOT '
    'NULL CHECK("text_chapter" >= 0), "block_index" INTEGER NOT NULL '
    'CHECK("block_index" >= 0), "char_offset" INTEGER NOT NULL DEFAULT 0 '
    'CHECK("char_offset" >= 0), "updated_at" INTEGER NOT NULL, PRIMARY KEY '
    '("book_id"))',
  );
  await db.execute(
    'CREATE TABLE "text_correction_points" ("book_id" TEXT NOT NULL '
    'REFERENCES items (id) ON DELETE CASCADE, "audio_chapter_id" TEXT NOT '
    'NULL, "audio_ms" INTEGER NOT NULL CHECK("audio_ms" >= 0), "text_block" '
    'INTEGER NOT NULL CHECK("text_block" >= 0), "word_offset" INTEGER NOT '
    'NULL CHECK("word_offset" >= 0), "created_at" INTEGER NOT NULL, PRIMARY '
    'KEY ("book_id", "audio_chapter_id", "audio_ms"))',
  );
  await db.execute(
    'CREATE INDEX text_correction_points_chapter ON text_correction_points '
    '(book_id, audio_chapter_id)',
  );
}
