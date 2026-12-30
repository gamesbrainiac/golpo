/// Schema v11: what was really played of a book, the answer to the question
/// about books begun before, and the summaries (add-book-summaries design D8,
/// D15 and D16).
library;

import 'library_migration.dart';

/// Step 10 -> 11: creates `played_stretches`, `heard_before_answers` and
/// `book_summaries`, all empty. Nothing existing is touched and nothing is
/// derived from the stored positions: a position may come from a jump, so the
/// listener is asked instead. `book_id` cascades in all three.
const LibraryMigrationStep m0011ListeningHistory = LibraryMigrationStep(
  toVersion: 11,
  name: 'm0011_listening_history',
  apply: _apply,
);

Future<void> _apply(MigrationContext db) async {
  await db.execute(
    'CREATE TABLE "played_stretches" ("book_id" TEXT NOT NULL REFERENCES '
    'items (id) ON DELETE CASCADE, "start_ms" INTEGER NOT NULL '
    'CHECK("start_ms" >= 0), "end_ms" INTEGER NOT NULL, '
    'PRIMARY KEY ("book_id", "start_ms"), CHECK ("end_ms" > "start_ms"))',
  );
  await db.execute(
    'CREATE TABLE "heard_before_answers" ("book_id" TEXT NOT NULL REFERENCES '
    'items (id) ON DELETE CASCADE, "heard" INTEGER NOT NULL '
    'CHECK ("heard" IN (0, 1)), PRIMARY KEY ("book_id"))',
  );
  await db.execute(
    'CREATE TABLE "book_summaries" ("book_id" TEXT NOT NULL REFERENCES items '
    '(id) ON DELETE CASCADE, "kind" TEXT NOT NULL CHECK("kind" IN '
    "('chapter', 'storySoFar', 'character', 'place')), "
    '"subject" TEXT NOT NULL, "name" TEXT NULL, "audio_chapter" INTEGER NOT '
    'NULL CHECK("audio_chapter" >= 0), "text_chapter" INTEGER NOT NULL '
    'CHECK("text_chapter" >= 0), "block_end" INTEGER NOT NULL '
    'CHECK("block_end" >= 0), "model" TEXT NOT NULL, "fingerprint" TEXT NOT '
    'NULL, "body" TEXT NOT NULL, "created_at" INTEGER NOT NULL, '
    'PRIMARY KEY ("book_id", "kind", "subject"))',
  );
}
