# Design

## Context

The foundation change provides the app shell, Riverpod, go_router, the BDD harness and quality gates. Domain logic lives in `packages/golpo_core/` with no Flutter imports; UI and platform glue live in `app/`. Playback (add-playback) will read and write positions through the repository defined here. See proposal.md for motivation and the specs for requirements.

## Goals / Non-Goals

**Goals:**
- One import pipeline used by picker, share, watched folder, zip and downloads.
- A repository interface in core that playback and plugin changes depend on.
- Safe, testable migrations and relative file references.

**Non-Goals:**
- Playback engine, plugin runtime, download scheduling, cloud sync.
- Writing tags back into audio files.

## Decisions

1. **Storage: Drift/SQLite in `packages/golpo_core/lib/library/db/`.** Tables: items (book or folder, parent id, sort order), book_parts (relative path, duration, size), chapters, progress, settings. Alternative: Isar or JSON files; rejected for weaker migration tooling and query power. Writes use transactions to satisfy crash safety.
2. **Identity and paths.** Books get a UUID. Files are stored under `<app storage root>/Books/<uuid>/` and referenced only by relative path; the root is resolved at runtime in `app/lib/platform/storage_root.dart`. A single resolver rejects `..` and absolute paths.
3. **Import pipeline in `packages/golpo_core/lib/library/import/`.** Stages: discover, validate, hash, copy, read metadata, persist. Runs in a Dart isolate with chunked I/O and a cancellable token; progress is a stream. Content hash (size plus partial hash, full hash on collision) drives duplicate detection. Alternative: platform-native importers; rejected to keep one code path.
4. **Metadata reader behind an interface** `MetadataReader` in core, implemented in `app/` with a platform-agnostic tag package. Fake implementation used in tests. Cover images are re-encoded to a bounded size and cached in `Covers/`.
5. **Entry points.** `ImportService.importPaths`, `importFolder`, `importZip` and `ImportService.addCompletedDownload(descriptor)` (`bookId` assigned by the download manager at enqueue, idempotency key, source id, source URL, optional metadata and an optional cover image file; the library never fetches a cover URL, which keeps imports offline). Share and open-in glue is in `app/lib/platform/incoming_files/` with iOS document types and Android intent filters. The watched folder is the app Documents folder on iOS and, on Android, a folder the user chooses once with the system folder picker (persisted tree access, chosen in Settings; none chosen means no scan). It uses a launch scan plus a foreground poll with a size-stability check. Where the source cannot be removed after import (Android tree access) its content hash is remembered so it is not imported again.
6. **Zip handling** streams entries to disk, rejects path traversal, checks free space first, and removes partial output on failure.
7. **Library UI in `app/lib/features/library/`**: Riverpod providers over the repository, paged queries with database-side sorting, filtering and search (normalised title column for diacritic-insensitive match). Sort and filter choices stored in settings.
8. **Migrations** are numbered Dart steps in `packages/golpo_core/lib/library/db/migrations/`, each tested with a fixture database from the previous version. The database file is copied before migrating and restored on failure.
9. **Backup format** is versioned JSON (zip-wrapped) built in `packages/golpo_core/lib/library/backup/`; audio is excluded. Restore reconnects by content hash then by relative path.
10. **Missing-file check** runs lazily in a background isolate after launch and on opening a book.

11. **Playback fields and the adapter.** `progress` also holds the position before finish, the last pause time (smart rewind), an optional per-book speed and the last played time, and the repository answers `lastPlayedBook`. The playback-side interfaces `PlaybackStore` and the library side of `BookSource` are implemented by `add-playback` (its task 1.14) over `LibraryRepository`; this change does not implement them.
12. **Feature-owned tables.** A registration API in `packages/golpo_core/lib/library/db/` lets other features add tables, migrations (same ordered, pre-backed-up sequence), cascade-on-book-delete rules and `BackupSection`s. Bookmarks, playback settings and, later, companion-text links use it.
13. **Backup sections.** The backup holds core sections plus optional named sections. An unknown optional section of the same format version is skipped with a notice; a newer format version is refused.
14. **Delete.** Delete always removes the files; there is no keep-files option (private storage has no user-visible place for them and the watcher would re-import them). A loaded book is unloaded through the `BookLauncher` interface (`packages/golpo_core/lib/library/`, implemented by `add-playback` task 3.12).
15. **Theme setting.** The theme mode persisted by bootstrap-foundation 4.8 is adopted into the settings store once, keeping the user's choice.
16. **Audio and platform backup.** The `Books/` and `Covers/` directories are excluded from iCloud backup (`isExcludedFromBackup`) and Android auto backup rules.
17. **Landscape.** Library screens use the leading navigation rail and multi-column lists in landscape; dialogs scroll.
18. **BDD tagging.** Feature scenarios are tagged `@wip <task-id>` until their implementing task lands; that task removes the tag.

## Risks / Trade-offs

- [Large file copy doubles storage during import] -> check free space first, copy then delete the source only for the watched folder and zip temp files.
- [Platform tag parsers differ on edge cases] -> golden fixtures per format in `packages/golpo_core/test/fixtures/`.
- [iOS container path changes on update] -> relative paths only, covered by a test that swaps the root.
- [Watched folder races with partial copies] -> size-stability check before import.
- [Platform pickers copy large files to a cache first, so free space needs to cover the cache copy and the library copy] -> the free-space check counts both and the cache copy is deleted after import.
- [Position writes at high frequency] -> debounce in the repository; coordinate API with add-playback.

## Migration Plan

First schema version ships with this change. No prior data exists. Rollback is not applicable; later versions add forward migrations only.

## Open Questions

- Exact thresholds (duplicate partial-hash window, watched-folder stability time) can be tuned during implementation without changing specs.
