/// Schema v13: maps between the audio and the text of a book
/// (follow-the-audio design D4).
library;

import 'library_migration.dart';

/// Step 12 -> 13: creates `audio_text_map_books` and `audio_text_maps`, both
/// empty. Nothing existing is touched. They go with the book, its text and its
/// audio files by cascades, and are not in a library backup: a map can be made
/// again. The words heard while one is made are not in the database at all,
/// because the device's own backup copies it: `heard_file` names their file.
const LibraryMigrationStep m0013AudioTextMaps = LibraryMigrationStep(
  toVersion: 13,
  name: 'm0013_audio_text_maps',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "audio_text_map_books" ("book_id" TEXT NOT NULL REFERENCES '
    'items (id) ON DELETE CASCADE, "text_id" TEXT NOT NULL REFERENCES '
    'companion_texts (id) ON UPDATE CASCADE ON DELETE CASCADE, "text_print" '
    'TEXT NOT NULL, "stopped" INTEGER NOT NULL DEFAULT 0 CHECK ("stopped" IN '
    '(0, 1)), "refusal" TEXT NULL, "refused_audio" TEXT NULL, '
    'PRIMARY KEY ("book_id"), '
    'CHECK (("refusal" IS NULL) = ("refused_audio" IS NULL)))',
  );
  await db.execute(
    'CREATE TABLE "audio_text_maps" ("part_id" TEXT NOT NULL REFERENCES '
    'book_parts (id) ON DELETE CASCADE, "book_id" TEXT NOT NULL REFERENCES '
    'audio_text_map_books (book_id) ON DELETE CASCADE, "audio_print" TEXT NOT '
    'NULL, "done" INTEGER NOT NULL DEFAULT 0 CHECK ("done" IN (0, 1)), '
    '"starts" INTEGER NOT NULL DEFAULT 0 CHECK("starts" >= 0), "left_out" '
    'INTEGER NOT NULL DEFAULT 0 CHECK ("left_out" IN (0, 1)), "version" '
    'INTEGER NULL, "body" BLOB NULL, "heard_file" TEXT NULL, '
    'PRIMARY KEY ("part_id"), '
    'CHECK (("version" IS NULL) = ("body" IS NULL)), '
    'CHECK ("done" = 0 OR "body" IS NOT NULL), '
    'CHECK ("done" = 0 OR "heard_file" IS NULL))',
  );
}
