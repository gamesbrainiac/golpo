# Library persistence

Everything Golpo keeps about the library (books, folders, order, chapters, progress, settings, companion
text links, bookmarks, the plugin host's records, the download queue) is in one SQLite database, written
through Drift. This page is for a contributor. It describes the schema at version 13, what happens when the
file is opened, how to write a migration, and the backup format. The requirements are in
`openspec/changes/add-library/specs/library-persistence/spec.md`; the scenarios are in
`features/library-persistence/`; the decisions are in `openspec/changes/add-library/design.md` (decisions 1,
2, 8, 9, 12, 13 and L4). Where the code differs from them, this page describes the code (see "Where the
code differs from the design" at the end).

Neighbouring pages are not repeated here: [flavours.md](flavours.md) (the two editions keep separate
libraries; moving a library between them is a backup), [companion-texts.md](companion-texts.md) (the
companion text tables and the `companionTexts` backup section in use), [chapter-matching.md](chapter-matching.md)
(the match and correction rows), [acquisition.md](acquisition.md) (acquisition history and downloads) and
[platform-config.md](platform-config.md) (Android backup rules).

| Where | What |
| --- | --- |
| `packages/golpo_core/lib/library/db/` | tables (`tables.dart`), `LibraryDatabase`, the migration runner, outcomes, the feature registry; its own `README.md` is the short version of this page |
| `packages/golpo_core/lib/library/db/migrations/` | `core_migrations.dart` and one `m00NN_<what>.dart` per version |
| `packages/golpo_core/drift_schemas/` | `drift_schema_v1.json` to `drift_schema_v13.json`, the exported schema of each version |
| `packages/golpo_core/lib/library/backup/` | exporter, reader, importer, section registry, zip writer |
| `packages/golpo_core/lib/library_db_io.dart`, `library_backup_io.dart` | the `dart:io` and `sqlite3` parts (`openLibraryDatabase`, the zip deflater) |
| `app/lib/features/library/recovery/` | the screens for a library that did not open |
| `app/lib/features/settings/backup/` | the Export and Import controls |

## The schema at version 13

`LibraryDatabase.currentSchemaVersion` is 13 (`PRAGMA user_version`). The file is
`<application support directory>/golpo_library.sqlite` (`AppStorageRoot.databaseFileName`,
`app/lib/platform/storage_root.dart`). Ids are UUID text, never row numbers. Foreign keys are on
(`beforeOpen` runs `PRAGMA foreign_keys = ON`), so the cascades below are real.

### Core tables (Drift, `tables.dart`)

| Table | Purpose and key columns | Foreign keys |
| --- | --- | --- |
| `items` | books and folders in one tree: `id`, `kind` (`book` or `folder`), `parent_id`, `sort_order`, `title`, `title_normalized`, `author`, `author_normalized` (v3), `cover_path` (relative), `source_id`, `source_url`, `content_hash`, `added_at` | `parent_id` to `items`, cascade: deleting a folder deletes what is inside it |
| `book_parts` | the audio files of a book in play order: `book_id`, `part_index` (unique with `book_id`), `relative_path`, `duration_ms`, `size_bytes`; linked files (v2) also `document_uri` (Android `content:`, iOS `bookmark:<id>`), `grant_uri`, `display_name`, `modified_at_ms`, all null for a copied part | `book_id` to `items`, cascade |
| `linked_grants` (v2) | the access grants Golpo holds for linked files and folders: `uri` (key), `kind` (`document` or `tree`), `taken_at` | none |
| `chapters` | chapters on the book's own timeline: `book_id`, `chapter_index` (unique with `book_id`), `title`, `start_ms`, `end_ms` | `book_id`, cascade |
| `progress` | one row per book: `position_ms`, `finished`, `position_before_finish_ms`, `last_pause_at`, `speed`, `last_played_at` | `book_id` (the key), cascade |
| `settings` | key and value, both text, unknown keys kept. `details.file-read.<book id>` is `true` once the tags of that book's files were read for narrator, series and ISBN (task 2.3); not backed up. `details.search.books` and `details.search.progress` hold a search for missing details while there is one: book ids, plugin ids and names, and how each book ended, never a title; not backed up | none |
| `acquisition_attempts` (v4) | the audit record of search-and-download attempts: plugin, source id, title, method, credit cost, outcome, error code, times, `library_book_id` | none on purpose: the history outlives plugin removal and book deletion; no column for a token, cookie, header, response or URL |
| `companion_texts` (v5) | one row per companion text (see [companion-texts.md](companion-texts.md)); `book_id` is nullable and unique | `book_id` to `items`, **set null** on delete: the text becomes an unlinked text instead of disappearing |
| `text_chapter_matches`, `text_reading_positions`, `text_correction_points` (v5) | what belongs to the pair (audiobook, text) | `book_id`, cascade (`audio_chapter_id` in the corrections is plain text, not a reference) |
| `recent_searches` (v6) | the query text and when it ran: `fold_key` (key), `query`, `last_used` | none |
| `downloads`, `download_files` (v7) | the download queue, one row per title and one per file; no URL, header, key or token column | `downloads.target_book_id` to `items`, cascade; `download_files.entry_id` to `downloads`, cascade; `downloads.book_id` has none (the book does not exist until hand-off) |
| `play_queue` (v8) | the queued books: `book_id` (key), `position` (unique, 0 is the head) | `book_id`, cascade |
| `text_heard_points` (v9) | the places in the text found by listening, in the columns and with the key of `text_correction_points`; the user's own points win over them, and any unlink removes them | `book_id`, cascade |
| `book_details` (v10) | narrators, series with number, description, publisher, release date, language and ISBN, one row per detail: `book_id` and `field` (the key), `value` (text or JSON), `origin` (`user`, `file`, `plugin`), `plugin_id`. No row: not known; a row of the user without a value: cleared, never filled again. Author and cover stay in `items`; their row only names the file or plugin they are from, and those without one have an unknown origin | `book_id`, cascade |
| `played_stretches` (v11) | the audio that was really played: `book_id` and `start_ms` (the key), `end_ms`, in the book's own time. The stretches of a book lie apart | `book_id`, cascade |
| `heard_before_answers` (v11) | the answer to "Have you heard everything up to here?" about a book begun before v11: `book_id` (the key), `heard`. No row: not asked | `book_id`, cascade |
| `book_summaries` (v11) | the summaries an AI made: `book_id`, `kind` (`chapter`, `storySoFar`, `character`, `place`) and `subject` (the key), `name`, how far it reaches (`audio_chapter`, `text_chapter`, `block_end`), `model`, `fingerprint` of the text, `body`, `created_at`. Any unlink of the text removes them | `book_id`, cascade |
| `chapter_names` (v12) | the people and places an AI found in one chapter: `book_id` and `text_chapter` (the key), how far the text reached (`audio_chapter`, `block_end`), `model`, `fingerprint` of the text and the instruction, `body` (JSON; an empty list when there are none), `created_at`. Any unlink of the text removes them | `book_id`, cascade |
| `joined_names` (v12) | the same joined over the chapters heard, one row per book: `book_id` (the key), `model`, `fingerprint` of the chapters and the instruction, `body` (JSON: the chapters, and each person or place with its names and lines), `created_at`. Any unlink of the text removes it | `book_id`, cascade |
| `audio_text_map_books` (v13) | a book whose audio is laid beside its text by listening: `book_id` (the key), `text_id`, `text_print` (SHA-256 and converter version of the text), `stopped` by the listener, `refusal` with `refused_audio` (why text and audio do not fit, and for which files). Any unlink of the text removes it | `book_id` and `text_id`, cascade; `text_id` follows an update |
| `audio_text_maps` (v13) | the map of one audio file: `part_id` (the key), `book_id`, `audio_print` (length and size of the file), `done`, `starts` and `left_out` (files that brought the app down), `version` and `body` (times and numbers of words, no words), `heard_file` (the random name of the file with the words heard so far, null when done) | `part_id` to `book_parts` and `book_id` to `audio_text_map_books`, cascade |

Deleting a book therefore removes its parts, chapters, details, progress, played audio, summaries, people and places, audio maps, queue entry, text matches, reading position,
correction points, places found by listening and the download entry that targets it. It does not delete files: that is
`LibraryDeleter`, which deletes only what Golpo copied into its own storage and never a linked file.

**Words heard** while a map is made are not in the database, because the device's own backup copies the whole file. They
are in `HeardWords/` under the storage root, which both platforms leave out of it (`docs/platform-config.md`): one file
for each audio file whose map is not done, named by `audio_text_maps.heard_file`. A file that no row names is never read.
`DriftAudioTextMapStore` deletes it when it hears that the row went, and `cleanUp()` at the start of the app. The form of
the files is in `heard_word_log.dart`. A device restored from a backup has the rows without the files: what was not done
is listened to again.

**Details of a book** are read with `LibraryRepository.getMetadata`, edited with `updateBookDetails`, filled with
`fillMissingDetails` and taken back with `removePluginDetails`. The order of trust is user, file, plugin. A
description is at most 10,000 characters and never part of an error message or a log.

**What was played** is recorded by the player's `PositionSaver` and written with each position it saves, in the same
transaction (`ProgressStore.setPosition`), so there is no timer and no write of its own. A seek, skip, chapter jump,
pause or another book ends a stretch; one that touches a stored stretch is joined with it, so a book heard in many
sittings keeps few rows. A crash loses the last seconds and never adds any. A position and "finished" prove nothing and
add nothing. `HeardBefore.questionFor` says whether to ask about audio before the position and up to which chapter; a
yes stores it as played. "Reset progress" clears the stretches and the answer. Binding, unbinding and keeping one of
several copies move them.

**Summaries** are read and stored with `SummaryStore`, which returns a stored one while the place reached and the
fingerprint of the text are the same. They are not in a backup, and no error message holds one.

### Tables owned by features

Features add tables without touching the core schema (see "Feature tables" below). The app registers three
in `app/lib/features/library/library_providers.dart` (`libraryFeatureRegistryProvider`):

| Feature id | Tables | Backup sections |
| --- | --- | --- |
| `playback` | `playback_settings`; `playback_bookmarks` (cascade on `book_id`, index `playback_bookmarks_book_position`) | `playback`, `bookmarks` |
| `plugin` | `plugin_logs`, `plugin_kv`, `plugin_key_pins`, `plugin_cookies`, `plugin_installs`, `plugin_revocation_state`, `plugin_bundled_seeded`, `plugin_credit_ledger`, `plugin_credit_alerts`, `plugin_settings`, `plugin_suspensions`, `plugin_account_cache`, `plugin_book_metadata` (cascade on `book_id`), `plugin_update_checks` | none |
| `companion` | none (its tables are core, v5) | `companionTexts` |

A feature's own version is in the bookkeeping table `feature_schema` (`feature_id`, `version`), not in
`user_version`.

### Indexes and the query each serves

| Index | Columns | Serves |
| --- | --- | --- |
| `items_parent_order` | `items (parent_id, sort_order)` | listing one level of the tree in every sort order |
| `items_title_normalized` | `items (title_normalized)` | the title sort |
| `items_content_hash` | `items (content_hash)` | duplicate detection (`findBooksByContentHash`) |
| `items_added_at` | `items (added_at)` | the "recently added" sort |
| `book_parts_book_order` | `book_parts (book_id, part_index)` | a book's parts in order |
| `chapters_book_order` | `chapters (book_id, chapter_index)` | a book's chapters in order |
| `progress_last_played` | `progress (last_played_at)` | the "last played" sort and the last played book |
| `acquisition_attempts_started`, `acquisition_attempts_plugin_started` | start time; plugin and start time | the history list and its per-plugin view |
| `text_correction_points_chapter` | corrections of one chapter | the corrections of the chapter being read |
| `recent_searches_last_used` | `last_used` | the recent searches, newest first |
| `downloads_queue_order`, `downloads_plugin_item` | `queue_order`; `plugin_id, item_id` | the queue in order; finding the entry of a plugin item |

`packages/golpo_core/test/library/large_library_perf_test.dart` (tag `perf`, run by `make check` with every
`dart test`) seeds 5,000 books in a real file and pins the plans with `EXPLAIN QUERY PLAN`:
every sort order reads a level through `SEARCH i USING INDEX items_parent_order` and never `SCAN i`; "recently
played" joins `progress` by its primary key; and search is **one pass over `items`** (`instr` on
`title_normalized` and, for books, `author_normalized`) with no per-row subquery, so a mid-word match scans
the table. There is no full-text index; the test holds that scan to the 250 ms budget instead. The first page
and a deep page (offset 1,000) of each sort have a one-second budget. Budgets go through
`budget()` from `golpo_bdd`.

### Where settings and progress live

- **Progress.** One `progress` row per book, a position in milliseconds on the whole book's timeline (the
  part is derived from it with the parts' durations), clamped to the book's duration. `DriftProgressStore`
  keeps the latest position in memory and writes at most once per interval (2 s by default); pause, switching
  books and `flush()` write at once, and the backup flushes first.
- **Settings.** The `settings` table through `SettingsStore`: it never deletes or rewrites a row it was not
  asked to change, so a key a newer version wrote survives a downgrade. Keys include `library.sort`,
  `library.filter`, `library.watchedFolderTreeUri`, `reader.*`, `search.*`, `downloads.*`, `companion.*` and
  `book.<id>.*`. Playback settings are in `playback_settings`, plugin settings in `plugin_settings`.

### What is deliberately not in the database

- **Audio and covers.** Copied audio is `Books/<book id>/`, covers are `Covers/<id>.jpg`, companion texts are
  `Texts/<text id>/`, all under the storage root. The database holds only paths **relative** to the root
  (`RelativePath` rejects absolute paths and `..`; `StorageResolver` is the one place that makes them
  absolute), so a changed container path breaks nothing. A linked file is not on disk under the root at all:
  the row holds its document reference and grant.
- **Plugin secrets.** API keys, tokens and content keys are in the platform keychain or keystore through
  secure storage, never in this file. Android's backup rules exclude the secure storage files
  (`app/android/app/src/main/res/xml/backup_rules.xml`).
- **Downloaded bytes** while in progress, and the installed plugin bundles, which are files.

## Opening the database

The app opens the file only through `openLibraryDatabase(path, features: ...)` (`package:golpo_core/library_db_io.dart`).
It is lazy: the first query runs `LibraryMigrationRunner.prepare(path)` and either opens the database or
fails every query with a `LibraryOpenException` that carries the outcome. Drift never migrates
(`LibraryDatabase` has no `onUpgrade`). The app opens it after the first frame
(`libraryDatabaseProvider`), so the cost never delays the splash.

| Outcome | Meaning | What the file looks like afterwards |
| --- | --- | --- |
| `LibraryOpened` | ready; carries `fromVersion`, `toVersion`, `created`, the features that migrated and `newerFeatures` | current |
| `LibraryNewerSchema` | `user_version` is above 13 | not opened, not written |
| `LibraryMigrationFailed` | a migration did not finish; `reason` (`LibraryMigrationFailure`), `fromVersion`, `toVersion`, `databaseIntact`, and the failed step or feature | the original, unless `databaseIntact` is false |
| `LibraryCorrupt` | not a SQLite file, a failed `quick_check`, or an unreadable schema (`schemaVersion` when known) | not changed, not deleted |

`LibraryMigrationFailure` values: `insufficientStorage` (the pre-migration copy did not fit), `backupFailed`,
`databaseInUse`, `openFailed`, `noMigrationPath` (no step chain from the stored version), `stepFailed`,
`verificationFailed` (version, `integrity_check` or `foreign_key_check` failed), `interrupted` (a previous
run was killed; the copy was put back and the next start migrates again), `backupDamaged`, `backupMissing`,
`restoreFailed` and `createFailed`. The last four are the cases where `databaseIntact` is false; the files
are left as found (or, for `restoreFailed`, the marker and copy are kept and the next start retries).

A database that holds a feature this build does not register opens normally and the feature's tables are left
alone. A feature stored at a newer version than registered is listed in `LibraryOpened.newerFeatures` and
disabled for the run; the library still opens.

### What the app shows

`app/lib/features/library/recovery/library_open_problem.dart`, shown by the Library screen and the folder
screen (`library_screen.dart`, `library_folder_screen.dart`) when the level provider fails with a
`LibraryOpenException`:

- **`LibraryNewerSchema`**: "This library needs a newer Golpo", with the promise that nothing was changed or
  deleted. The wording is neutral about where updates come from, so it is right in both editions.
- **`LibraryMigrationFailed` and `LibraryCorrupt`**: "Your library could not be opened normally" (a heading
  and live region, announced once), a reason that follows the outcome (not enough space; still in use; a new
  library could not be created; the file could not be read; an update did not finish and the library was
  put back; or, when `databaseIntact` is false, that the files were left as found), and the line that
  importing, moving, deleting and changing books is switched off until the library opens.
- Both screens have one action, **Try again**, which invalidates the storage root and database providers and
  opens from the start. The failed step's name is in the outcome but is not shown.

Tests: `app/test/features/library/recovery_screens_test.dart`; scenarios in
`features/library-persistence/schema-migrations-ui.feature`.

### What recovery the core offers today

The restore of the pre-migration copy (below) is automatic and is all there is. Plainly, the core has:

- **no read-only opener**: the spec says the app "starts in read-only recovery mode", but nothing reads a
  database that did not open; the screens above replace the library, so the user sees no books at all;
- **no export from an unopened file**: a user whose library is corrupt cannot make a backup of what is in it;
- **no "start fresh"** (delete or move the bad file aside and create a new library), and no way to restore
  from the kept `.pre-migration` copy by hand in the app;
- **no handling outside the Library tab**: the screens exist only for the two Library screens; other parts of
  the app that read the database (player, search, Settings) fail with the same exception and show their own
  generic error state.

## Migrations

### How a migration runs

Files next to `golpo_library.sqlite` (`LibraryDbFiles`):

| File | Meaning |
| --- | --- |
| `.pre-migration` | the copy taken before migrating, a complete SQLite file; kept after a successful migration until the next successful start |
| `.migrating` | the marker: present exactly while the live file may differ from the copy; records the versions and the copy's size and SHA-256 |
| `.pre-migration.tmp`, `.migrating.tmp`, `.creating` | partial files, deleted on every start |

The protocol, in the header of `migration_runner.dart`:

1. A marker found on start means a migration was interrupted: the copy is checked against the marker and
   renamed over the database (live `-wal`, `-shm` and `-journal` removed first). The outcome is
   `LibraryMigrationFailed(interrupted)`; the next start migrates again.
2. The stored version is read from the file header (or through SQLite when a WAL or journal holds data).
3. Newer than supported: `LibraryNewerSchema`, nothing written.
4. Older: checkpoint, `quick_check`, copy (hashed, fsynced, read back and compared), rename into place, write the
   marker, then **one transaction per version** holding every step for that version, ending with
   `PRAGMA user_version`; then verify (`user_version`, `integrity_check`, `foreign_key_check`), checkpoint,
   close, and delete the marker (the commit point). Any failure after the marker restores the copy.
5. Current: `quick_check`; the copy from the last migration is deleted.

Free space is not measured in advance: a full disk while copying is the `insufficientStorage` outcome and
changes nothing.

### Writing a migration

The short form is `packages/golpo_core/lib/library/db/README.md`; the steps are:

1. **Change the tables** in `packages/golpo_core/lib/library/db/tables.dart` and add the table to the
   `@DriftDatabase` list in `library_database.dart`.
2. **Bump `LibraryDatabase.currentSchemaVersion`** (and fix the version-number places below).
3. **Add `migrations/m00NN_<what>.dart`** (NN is the new version, four digits with leading zeros) defining a
   `const LibraryMigrationStep` with `toVersion: NN`, a stable non-sensitive `name` (`m00NN_<what>`; the
   registry rejects a duplicate) and `apply`.
4. **Register it** at the end of `coreLibraryMigrationSteps` in `migrations/core_migrations.dart`. A version
   with no step gives `noMigrationPath` for every older database, so there are no gaps.
5. **Regenerate** the generated code and the schema snapshot (both are committed):

```sh no-check
cd packages/golpo_core
fvm dart run build_runner build --delete-conflicting-outputs
fvm dart run drift_dev schema dump lib/library/db/library_database.dart drift_schemas/
```

6. **Write the tests** (below) and run `make check`.

Rules for a step:

- **Forward only.** There is no downgrade; an older app refuses a newer file (`LibraryNewerSchema`).
- **Never edit a shipped step or an exported `drift_schemas/` file.** Add a new version.
- **Write the SQL exactly as Drift would create the table** (the test compares the schema of a migrated file
  with a new one). To add a column in the middle, rebuild: create `_new`, copy, drop, rename, recreate the
  indexes (see `m0002_linked_files.dart`, `m0003_author_search.dart`). Adding a table is one `CREATE TABLE`
  (`m0008_play_queue.dart`).
- **Do not issue `BEGIN`, `COMMIT`, `ROLLBACK` or `PRAGMA foreign_keys`.** The runner opens the connection
  with foreign keys off (so rebuilds work) and owns the transaction.
- **No data loss.** Every existing row must be present after the step. A table with a foreign key to `items`
  declares `REFERENCES items (id) ON DELETE CASCADE` unless it has a documented reason not to.
- **Transactional and restorable.** A throw (or a `foreign_key_check` violation, or a failed final check)
  rolls the transaction back and puts the pre-migration copy back; the user sees the recovery screen and the
  next start tries again. Nothing in a step may have effects outside the database file.
- **Device-local data.** Say in the file's header comment when the table is not in a backup, and add a test
  that an export holds none of it (see `text_heard_points`, `play_queue`, `recent_searches`, `acquisition_attempts`).

### Tests every migration needs

The newest one is the model: `m0013_audio_text_maps.dart` with
`packages/golpo_core/test/library/migration_audio_text_maps_test.dart`. It:

1. starts from a checked-in database of the previous version with rows in every table
   (`test/fixtures/db/library_v12.sqlite`, written by `generate_v12.dart` before the version changed);
2. migrates with `coreLibraryMigrations()` and asserts `(fromVersion, toVersion, migrated)`, `user_version`, that
   **every old row is unchanged** and the new table is empty, and `integrity_check`;
3. compares the schema (`schemaOf`) of the migrated file with a freshly created one;
4. checks the behaviour the step adds (cascade on delete, checks);
5. checks that a database one version newer (`user_version = 14` there) is refused and not changed.

The tests for versions 2 to 8 build the previous version instead, by running the older steps over
`library_v1.sqlite` (`generate_v1.dart`). Other models: `migration_play_queue_test.dart`, `migration_m0002_test.dart`,
`migration_m0003_test.dart`, `migration_m0004_test.dart`, `migration_downloads_test.dart` and
`migration_search_test.dart`.

**Version-number places tests assert.** After a bump these fail until updated (in
`packages/golpo_core/test/library/` unless the path says otherwise):

- `db_schema_test.dart` ("schema version is 13": `db.schemaVersion` and `currentSchemaVersion`);
- `migration_runner_test.dart` (a literal `13` after migrating, and `14` for the newer-database case);
- `migration_m0002_test.dart`, `migration_m0004_test.dart`, `migration_downloads_test.dart` (`userVersionOf(path)`
  equals 13), `migration_m0003_test.dart` (`(2, 13)`) and `registry_test.dart` (`(1, 13)` and `userVersionOf` 13);
- `migration_play_queue_test.dart` (`(7, 13)` and `14`), `migration_heard_points_test.dart` (`(8, 13)` and `14`),
  `migration_book_details_test.dart` (`(9, 13)` and `14`),
  `migration_listening_history_test.dart` (`(10, 13)` and `14`), `migration_names_test.dart` (`(11, 13)` and `14`), `migration_audio_text_maps_test.dart` (`(12, 13)` and `14`), `test/companion/schema_test.dart` (`(4, 13)` and `14`) and `test/steps/library_migration_steps.dart` (its list of
  steps and `targetVersion: 13`); a new migration also adds its own test file;
- `test/downloads/preparing_entry_store_test.dart` (`db.schemaVersion`);
- `test/fixtures/backup/manifest.json` (`schemaVersion`, the golden of `backup_export_test.dart`);
- `test/downloads/preparing_entry_store_test.dart` (`db.schemaVersion` equals 13);
- the doc comment of `LibraryDatabase`, this page, and `db/README.md` ("Drift schema v13").

The tests that use `LibraryDatabase.currentSchemaVersion` need no change. `schema_snapshot_test.dart` fails
when `schemaVersion` has no `drift_schemas/drift_schema_vN.json` (any version from 1 up) and when the snapshot of
the current version disagrees with the code on table names, column names and nullability, or index names, so
forgetting step 5's second command is caught. It does not compare column types, defaults or constraints (that
needs `drift_dev`'s schema tools, which a plain test run does not have); the migration tests compare a migrated
file with a fresh one for those.

### Feature tables

A feature adds tables with a `LibraryFeature` (`library_feature.dart`) registered before the database opens:
its `id` (table names start with it), `tables`, `bookTables` (table to book column; the runner checks a real
cascading key), `steps` (the feature's own versions 1, 2, 3 with no gaps), an optional `onBookDeleted` hook
(runs in the delete transaction; a throw cancels the delete) and `backupSections`. Its steps run in the same
pass as the core steps, after the same copy, one transaction per feature version, with the same restore. A
step may create only the tables it declares. The sample is `test/library/sample_feature.dart` and
`registry_test.dart`.

## The backup format

An export is one zip file (`golpo-backup-YYYY-MM-DD-HHMMSS.zip`), written to `<name>.part` and renamed on
success, so no partial file is left. It is JSON and cover images; **never audio**. The same library and clock
give the same bytes (sorted keys, display order).

```text
manifest.json              written last
sections/library.json      the tree: folders, books with files and chapters
sections/progress.json     progress per book
sections/settings.json     settings, secrets and device settings removed
sections/<id>.json         one per registered optional section
sections/<id>/<name>       that section's attachments, if any
covers/<book id>.<ext>     covers that exist on disk
```

### The manifest

`manifest.json` carries `format` (`golpo-backup`), **`formatVersion`** (1, `backupFormatVersion`),
**`schemaVersion`** (the database version of the exporting app, 13 today), `appVersion`, `createdAt`,
`sections` (each with `id`, `version`, `entry`, `required`, `size`, `sha256` and its attachments), `covers`
(book id, entry, size, SHA-256), `coverCount`, and `excludedSettings` (the names of the settings left out).
The reader checks every named entry against its size, SHA-256 and CRC.

- `formatVersion` is the version of the container and the core sections. Newer than the app: refused. Older
  than `oldestSupportedBackupFormatVersion` (1): not a backup.
- Each section has its own `version`. A core section newer than 1 is a newer format; an optional section newer
  than the app's registered version is skipped with a notice.
- `schemaVersion` is read and kept in `BackupManifest.schemaVersion` but **nothing compares it**: a backup
  restores into any app whose format reader accepts it, whatever the database version.

### Sections

| Section | Required | Content | Version |
| --- | --- | --- | --- |
| `library` | yes | folders and books (`id`, `parentId`, `sortOrder`, `title`, `author`, `addedAt`, `contentHash`, `coverPath`, `sourceId`, `sourceUrl`, `files` with `relativePath`, `sizeBytes`, `durationMs`, `chapters`; optional `details` by field with `origin`, `pluginId` and `value`); a linked part also has `documentUri`, `grantUri`, `displayName`, `modifiedAtMs` | 1 |
| `progress` | yes | position, finished, position before finish, last pause, speed, last played, per book; optional `played` (pairs of start and end) and `heardBefore` | 1 |
| `settings` | yes | the kept settings | 1 |
| `bookmarks` | no | bookmarks (`playback_bookmarks`) | 1 |
| `playback` | no | playback settings (`playback_settings`) | 1 |
| `companionTexts` | no | text link rows without the bytes, manual chapter matches, correction points, reading position | 1 |

A section id is a letter followed by letters, digits, `_` or `-` (at most 64); `library`, `manifest`,
`progress` and `settings` are reserved. An optional section whose export throws is left out and listed in
`BackupExported.skippedSections`; the export of the rest goes on. A required section that fails aborts the
export and leaves no file.

### What is excluded

Verified against the code and the owner decisions in `openspec/config.yaml`:

| Excluded | How |
| --- | --- |
| Audio files | never written; the backup holds paths relative to the storage root and linked references |
| The play queue (`play_queue`) | not a section; owner decision of 2026-12-25 |
| Places found by listening (`text_heard_points`) | not in the `companionTexts` section: they can be found again |
| Maps between audio and text, and words heard for them | not a section: they can be made again. The words are not in the database either |
| Acquisition history (`acquisition_attempts`) | not a section; the importer creates none and keeps the device's |
| Search history (`recent_searches`) and `search.*` settings | table not a section; `isBackupSettingExcluded` drops `search.` keys |
| Download network settings | `downloads.wifiOnly` and `downloads.network.<pluginId>` dropped; other `downloads.` keys stay. The download queue tables are not a section |
| Secrets | keys containing `apikey`, `api_key`, `api-key`, `oauth`, `credential`, `passwd`, `password`, `secret` or `token` (any case) are dropped; the real secrets are in the keychain and not in the database. Plugin tables are not a section |
| Device paths | a setting whose value contains the storage root path |
| The watched folder (`library.watchedFolderTreeUri`) | a `content://` tree address that only the exporting device holds a grant for: dropped on export (named in `excludedSettings`) and ignored on import, so an older backup that holds it changes nothing. After a restore the device keeps its own folder, or, with none chosen, Settings shows "No folder chosen" and "Choose a folder" |
| Per-install memory: `updates.*`, `download.handoff.*` | the release check's ETag and rate-limit window, and which download hand-offs this device completed; dropped on export, ignored on import |
| `companion.preserved.*`, `companion.matches.*`, `book.<id>.bound` | the first travels inside `companionTexts` with its rows; the others are derived or device memory |
| Linked grants (`linked_grants`) | not exported; a grant cannot move to another device |

`BackupExportContext`, the section interface and the registry are in `backup/backup_section.dart`.
`excludedSettings` in the manifest lists what was dropped, by name.

### Importing

`BackupImporter.import(fileSystem, path, mode: ...)`. The app (Settings, Backup) picks the file, shows how
many books and folders it holds, and asks: an empty library is restored with one confirmation; otherwise the
user chooses **Merge** or **Replace…**, and Replace asks a second time ("Replace your library?").

| | Merge | Replace |
| --- | --- | --- |
| Books and folders | added after the library's own; a book whose id **or content hash** is already in the library is not restored and keeps its own details, progress and feature data; a folder with the same id or the same name as a sibling folder is that folder | every book and folder is removed (with parts, chapters, progress and feature rows, through the same cascade and hooks as deleting) and the backup's tree is restored in its order |
| Settings | the library's value wins; the backup adds the others | the backup's value overwrites; settings it does not hold are kept |
| Audio files | never touched | never deleted: copied audio of a removed book stays on disk (a restored book with the same id finds it again), a linked file is never touched, grants are not released |
| Optional sections | restore rows of the books this import wrote only | the same |

Both run in **one transaction**: a failure leaves the library as it was and removes cover files written for it.
Restored books keep the ids they had.

**Reconnecting audio** copies nothing. A copied part is present when its file exists under `Books/<id>/`; a
linked part when its grant is still held, its document is readable and its size matches (and the partial
hash gives the backup's content hash when it can be checked). A part that is not present is restored as
"File missing" with progress kept; a linked part whose grant or document is gone, or whose content is
only in iCloud, keeps its reference so "Find the file" can link it again; a readable but changed one loses the reference. In replace mode a library book
with the same content hash lends its verified links. After a reinstall every grant is gone, so linked books
come back missing.

**Unknown or newer parts**

- An optional section this app does not register: skipped, with a notice
  (`BackupImportNoticeKind.unknownSectionSkipped`), the rest restored.
- An optional section with a version above the registered one: skipped with a notice (`sectionNewerVersion`).
- A section that fails to restore: only its own writes are undone (a savepoint), it is reported
  (`sectionFailed`), and the core data stays restored.
- A **required** section this app does not know, or `formatVersion` above 1: refused as a newer backup
  ("This backup was made by a newer version of Golpo. Update Golpo to restore it.").
- Not a zip, no manifest, wrong `format`, bad JSON, a hash or CRC mismatch, an unsafe entry name, a missing
  core section: refused, nothing changed ("This file is not a Golpo backup."). A file that cannot be read:
  "The backup file could not be read."

**Between editions** (store to open and back) a backup is the way: the file does not depend on the flavour,
and each edition keeps its own database (see [flavours.md](flavours.md)). Plugin secrets do not travel; a
plugin that needs sign-in asks again.

### Limits on import

`BackupImportLimits` (`backup_reader.dart`) bounds a hostile file, and the zip reader checks the central
directory and every local header before anything is read into memory:

| Limit | Value |
| --- | --- |
| archive file | 1 GiB |
| entries | 20,000 |
| central directory | 4 MiB |
| manifest | 4 MiB |
| one section document or attachment | 64 MiB |
| one cover | 4 MiB |
| sum of every entry the manifest names | 512 MiB |
| compression ratio of an entry over 1 MiB | 100 |

Entry names that climb out (`..`) or are absolute are refused; a cover path outside `Covers/` writes nothing.
On export, `BackupExporter` estimates the size and returns `BackupInsufficientStorage` before writing when the
destination reports less free space; the app passes the platform free-space probe (`freeSpaceProbeProvider`,
asked about the folder the file goes to). An unknown answer (no figure, an error) proceeds, and a full disk is
then caught while writing; neither case leaves a file (`.part` is removed). The export streams the library, so 50,000 books stay in bounded memory and more
than 65,535 entries use zip64.

## Where the code differs from the design

- **Read-only recovery mode** (spec, "Migration fails"): not built. The app shows a recovery screen with
  "Try again" and no library (see above). Design decision 8 mentions only the copy and restore.
- **Positions "for each book and each part"** (spec): one position per book on the whole book's timeline;
  the part is derived.
- **Companion text links** are core tables (schema v5), not a feature-owned table (design decision 12 names
  them as a later user of the registry). The `companion` feature carries only the backup section.
- **Restore "by content hash then by relative path"** (decision 9): by path (and, for linked parts, grant, size
  and hash). The hash is used to find a link to lend only in replace mode.
- **Linked parts in a backup** (spec, "Linked books are exported by reference"): the spec says each part's
  content hash; the code writes the book's `contentHash` and each part's size, not a hash per part.
- **Manifest `schemaVersion`** is written and read but never used.
- **`Books/` and `Covers/` excluded from platform backup** (decision 16): built in LIB-119, and the same rule also leaves out `Texts/`, `Downloads/` and `PendingDelete/` (see [platform-config.md](platform-config.md), "Device backups"). Not observable without a device.
- **Most tests per migration use the v1 fixture**: the README asks for a fixture of version N-1; the tests for
  versions 2 to 8 build version N-1 from the one v1 fixture (versions 9 to 13 have a fixture of the version before). `db/README.md` also lists only the fixture route.

## Tests that guard each part

| Part | Tests (under `packages/golpo_core/test/library/` unless noted) |
| --- | --- |
| Schema snapshot present and in step with the code | `schema_snapshot_test.dart` |
| Details of a book, their sources and who replaces whom | `book_metadata_test.dart` |
| Played audio, the question about it, summaries | `played_audio_store_test.dart`, `test/playback/played_audio_recording_test.dart`, `test/summaries/heard_before_test.dart`, `test/summaries/summary_store_test.dart` |
| Schema, cascades, defaults | `db_schema_test.dart`, `settings_store_test.dart`, `progress_store_test.dart` |
| Query plans and budgets | `large_library_perf_test.dart`, `library_search_test.dart`, `library_sort_test.dart` |
| Opening: newer, corrupt, kill points, restore problems | `migration_runner_test.dart` |
| One test per migration | `migration_m0002_test.dart`, `migration_m0003_test.dart`, `migration_m0004_test.dart`, `migration_search_test.dart`, `migration_downloads_test.dart`, `migration_play_queue_test.dart`, `migration_heard_points_test.dart`, `migration_book_details_test.dart`, `migration_listening_history_test.dart`, `migration_names_test.dart`, `migration_audio_text_maps_test.dart` |
| Feature tables and hooks | `registry_test.dart`, `sample_feature.dart` |
| Recovery screens | `app/test/features/library/recovery_screens_test.dart` |
| Backup export | `backup_export_test.dart`, `backup_secret_settings_test.dart` |
| Backup import, limits, linked parts, sections | `backup_import_test.dart` |
| Relative paths | `storage_root_test.dart` |
| Scenarios | `features/library-persistence/*.feature` (`schema-migrations`, `feature-owned-tables`, `backup-export`, `backup-import`, `data-stays-on-device`, `file-references`, `large-collections`) with steps in `packages/golpo_core/test/steps/` |
