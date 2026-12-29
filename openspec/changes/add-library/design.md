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
2. **Identity and paths.** Books get a UUID. Copied files (share sheet, zip, watched folder, downloads) are stored under `<app storage root>/Books/<uuid>/` and referenced only by relative path; the root is resolved at runtime in `app/lib/platform/storage_root.dart`. A single resolver rejects `..` and absolute paths.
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
14. **Delete.** Deleting a book whose files Golpo copied into its storage removes those files; there is no keep-files option (private storage has no user-visible place for them and the watcher would re-import them). Deleting a linked book never deletes the user's file (decision L5 below). A loaded book is unloaded through the `BookLauncher` interface (`packages/golpo_core/lib/library/`, implemented by `add-playback` task 3.12).
15. **Theme setting.** The theme mode persisted by bootstrap-foundation 4.8 is adopted into the settings store once, keeping the user's choice.
16. **Audio and platform backup.** The `Books/` and `Covers/` directories are excluded from iCloud backup (`isExcludedFromBackup`) and Android auto backup rules.
17. **Landscape.** Library screens use the leading navigation rail and multi-column lists in landscape; dialogs scroll.
18. **BDD tagging.** Feature scenarios are tagged `@wip <task-id>` until their implementing task lands; that task removes the tag.

## Risks / Trade-offs

- [Large file copy doubles storage during import] -> check free space first, copy then delete the source only for the watched folder and zip temp files. Picked files and folders are no longer copied (L1).
- [Platform tag parsers differ on edge cases] -> golden fixtures per format in `packages/golpo_core/test/fixtures/`.
- [iOS container path changes on update] -> relative paths only, covered by a test that swaps the root.
- [Watched folder races with partial copies] -> size-stability check before import.
- [Platform pickers copy large files to a cache first] -> superseded by L1: the Android picker runs with `copyToCache: false`, so nothing is staged; share-sheet files are read once from their URI into storage.
- [Position writes at high frequency] -> debounce in the repository; coordinate API with add-playback.

## Migration Plan

First schema version ships with this change. No prior data exists. Rollback is not applicable; later versions add forward migrations only.

## Open Questions

- Exact thresholds (duplicate partial-hash window, watched-folder stability time) can be tuned during implementation without changing specs.

## Grouping (task 3.25, 2026-12-29)

The owner chose row B of three mockups: drag one tile onto another. The rules and the sizes of the zones are in the spec
("Group by dragging"). Choices made while building it:

- **The finger decides, not the lifted cover.** The zone is computed from where the finger is and from where the tiles are, not with
  drop targets, because the gaps belong to no tile and because the shelf scrolls under a finger that does not move. The lifted cover
  is held at its lower right, so the words at the foot of the tile under the finger show.
- **The message floats above the mini player.** It covers neither the mini player nor the tab bar while Undo is offered,
  and stays 8 seconds.
- **Undo needs no schema change.** The move answers what it changed (former parents, former order of every folder it
  touched, the folder it made); the message holds that in memory. After a restart there is no Undo. Items that came to one of these
  folders since stay, after the others; a new folder that holds something else by then stays too.
- **The highlighted book of another folder** has no place at the root, so the new folder takes the place of the dragged
  tile. It is made at the root, where the user is looking, and not in the folder of the book. "New folder" in "Move to" follows
  the same rule: the folder is made on the shelf on screen, and from a search result in the folder of the item.
- **A folder tile** reads its first four children with one short query of its own and decodes their covers small; the tile is there
  before them.

## Link-in-place imports and the Android folder entry point (owner decisions of 2026-12-15)

Binding source: `openspec/config.yaml`, "Local imports link in place" and "Folder import gets its Android entry point now". This section replaces, for picked files and folders, the copy stage of decision 3 and the "always removes the files" rule of decision 14. Tasks: 1.20 to 1.22, 2.19 to 2.31 and 3.20.

### What is true today (read from the code on 2026-12-15)

- `ImportPipeline` (`packages/golpo_core/lib/library/import/import_pipeline.dart`) runs validate, hash, copy, read metadata, persist. Sources are absolute paths (`ImportRequest.sourcePaths`); the format comes from the file name's extension; the content hash is `partialContentHash` (size plus the first and last 64 KiB, `content_hash.dart`) with a full streaming SHA-256 only on a candidate collision (`import_duplicates.dart`). Metadata is read from the copy in `Books/<id>/`, not from the source.
- Schema v1 (`db/tables.dart`, no migration steps yet): `book_parts.relative_path` is relative to `Books/<book id>/`; covers are `Covers/<id>.jpg`. Every part is assumed to live under the storage root (`LibraryBookSource`, `LibraryAvailability`, `LibraryDeleter`, `LibraryRelocator`, the backup exporter writes `relativePath`, `sizeBytes` and the book's `contentHash`).
- `FolderImporter` (LIB-207) takes a directory path and a `DirectoryLister`; covers are picked up as `coverFilePath` (a path).
- App picker (`app/lib/features/library/import/file_picker_gateway.dart`): `file_picker` 13.4.1 with its Android implementation `android_file_picker` 2.4.0 (MIT). It is called without Android options, so each document is copied to `cache/file_picker/<uuid>/` (first copy) and the pipeline copies it into `Books/` (second copy). `canPickFolder` is false on Android and iOS, so "Add books" shows no Folder choice there.
- `android_file_picker` 2.4.0 already offers what linking needs for picking: `AndroidSAFOptions(grant: lifetime, persistGrant: true, copyToCache: false)` makes it call `takePersistableUriPermission` and return the `content://` URI and provider size with no copy; `pickDirectory()` returns the tree URI (with a persisted grant when options are given); `releaseSAFGrant(uri)` releases. It does not read content URIs, enumerate a tree, or report a failed `takePersistableUriPermission` (it only logs it). `FileType.any` uses `ACTION_OPEN_DOCUMENT` (persistable); `FileType.audio` would use `ACTION_GET_CONTENT`, whose grants are not persistable, so the app must keep `FileType.any`.
- Readers: `TagMetadataReader` calls `audio_metadata_reader.readAllMetadata(File)`, which only uses `File.openSync` and, on the `RandomAccessFile`, `lengthSync`, `positionSync`, `setPositionSync`, `readSync`, `readIntoSync`, `closeSync`. The chapter readers go through `ByteSource` (`chapters/byte_source.dart`); `stream_duration.dart` walks MP3/ADTS frames through a 64 KiB window on a `RandomAccessFile` (a VBR MP3 without a Xing or VBRI header is read once end to end). All need a `dart:io` file today, and the format is taken from the path's extension.
- Player: `app/lib/platform/audio/audio_player_port.dart` already turns a location with a non-`file` scheme into `AudioSource.uri`, so a `content://` location reaches ExoPlayer unchanged; `LibraryBookSource` only ever builds `Books/<id>/...` paths and checks them with `File.exists`.

### Decisions

**L1. Android picking without a copy: the existing `file_picker` plus a small `documents` channel.** Files: `FilePicker.pickFiles(allowMultiple: true, type: FileType.any, androidOptions: FilePickerAndroidOptions(safOptions: AndroidSAFOptions(grant: lifetime, persistGrant: true, copyToCache: false)))`, which is `ACTION_OPEN_DOCUMENT` with multiple selection and a persisted read grant per document. Folder: `FilePicker.pickDirectory` with the same options, which is `ACTION_OPEN_DOCUMENT_TREE` with one persisted grant for the whole tree. Everything the plugin does not do goes through one Golpo method channel, `me.nafiulis.golpo/documents`, in `app/android/app/src/main/kotlin/me/nafiulis/golpo/DocumentsChannel.kt` (ContentResolver work on a background executor): `persistedGrants()`, `takeGrant(uri)` (to verify or repair a grant the plugin failed to take), `releaseGrant(uri)`, `stat(uris)` (display name, size, last modified, flags, or an error kind: `revoked`, `notFound`, `other`), `listTree(treeUri)` (children through `DocumentsContract.buildChildDocumentsUriUsingTree`, recursive, bounded by `FolderImportLimits`), `open(uri)` and `close(handle)` (below). Dart side: interface `DocumentAccess` with a fake in `packages/golpo_core/lib/library/linked/` (pure Dart), Android implementation in `app/lib/platform/documents/`. Grants are read-only; Golpo never asks for write access and never calls `DocumentsContract.deleteDocument`, so no code path can delete a user's file.
  - Alternatives: a new SAF package (`shared_storage` is unmaintained; `saf`-style packages copy into the app cache or are GPL-incompatible or young); a full custom picker in Kotlin (duplicates what the pinned plugin already does). No new dependency is needed.
  - After a pick the app checks `persistedGrants()` for every returned URI; a URI without a persisted grant is taken again with `takeGrant`, and a file whose grant cannot be kept is not added (summary reason "Golpo could not keep access to this file").

**L2. Grant budget.** Android keeps at most 128 persisted grants per app on Android 8 to 10 and 512 from Android 11 (the Tab S8 runs 14). When the limit is exceeded the system silently drops the app's OLDEST grants, which would make old books go missing without warning. Golpo therefore counts `persistedGrants()` before linking single files and never takes a grant past `limit - 16` (headroom for folders and the watched folder): files beyond it are not added and the summary tells the user to add their folder with "Folder" instead (open question Q1). A tree grant covers a whole folder with one grant, which is why the Folder entry point is the recommended way to add large collections. Grants no book refers to any more are released (delete, replace, relink), so the count does not leak. Implementation (task 2.26): `grantsOverBudget` in golpo_core counts the grants the system holds (the picker already took one per picked file, so they are counted without the picks); the first picks that fit keep theirs, the LAST ones are rejected with `RejectionReason.grantLimit` and their just-taken grant is released, so no book loses access. The limit comes from the platform through `GrantLimitSource.platformGrantLimit()` (Kotlin: 512 from Android 11, else 128; the fake takes `grantLimit`; the BDD scenario uses 8 with a headroom of 2). Start-up (`ImportPipeline.releaseOrphanGrants`, called after the stale-import cleanup) releases held grants no part refers to, and does nothing once any import was planned or started. A pick larger than the budget is taken by the picker before this code runs, so the platform may already have dropped old grants in that one moment; the pick-time check cannot prevent it.

**L3. Reading linked files without copying: file descriptors read with `pread` through `dart:ffi`.** `open(uri)` calls `ContentResolver.openFileDescriptor(uri, "r")`, checks with `fstat` that it is a regular, seekable file, keeps the `ParcelFileDescriptor` in a handle table and returns `{handle, fd, size}`. Dart reads with `pread(fd, buf, n, offset)` from libc through `dart:ffi` (`packages/golpo_core/lib/library/linked/io/fd_reader.dart`, exported only from `library_import_io.dart`): no file offset is shared, any isolate of the process can read the same fd, and nothing is reopened. On top of it:
  - `ChunkReader` for the content hash (same `partialContentHash`, two 64 KiB reads) and the full hash on collision;
  - `ByteSource` for the chapter readers;
  - a minimal `File`/`RandomAccessFile` adapter (`DescriptorFile`) implementing exactly the members listed above for `audio_metadata_reader` and `stream_duration.dart`; every other member throws `UnsupportedError`, and a test pins the used member list so an upgrade of the tag package that starts using another member fails a test instead of a device;
  - `MetadataReader.read(location, {AudioFormat? format})`: the format comes from the display name for linked files, because an fd path has no extension.
  - Alternatives: reopening `/proc/self/fd/<n>` as a path (simplest, but a reopen is a new permission check against the underlying file and fails on FUSE-backed shared storage on some devices, so it is kept only as a measured fallback the device test checks, step D3); a byte-range method channel (one platform call per read, too slow for frame walks); a partial temporary copy of the head and tail (MP4 `moov` and MP3 frame walks can be anywhere in the file).
  - Non-seekable or virtual documents (cloud providers that stream through a pipe, `FLAG_VIRTUAL_DOCUMENT`) cannot be linked: per open question Q2 the recommended behaviour is that they are copied into storage once, read straight from the descriptor (no cache copy), and the summary says "copied because it is not stored on this device".

**L4. Data model and migration (schema v2, the first real migration step).** `book_parts` gains `document_uri TEXT NULL` (non-null means linked; Android document URI, later an iOS bookmark id), `grant_uri TEXT NULL` (the persisted grant that covers it: the document itself for a picked file, the tree for a folder), `display_name TEXT NULL`, `modified_at_ms INTEGER NULL`. `relative_path` stays NOT NULL: for a linked part it holds the part's display path inside its link (file name, or `Disc 1/01.mp3` below a tree), checked by the same relative-path guard, so every existing reader of `relativePath` (relocate name matching, missing names, backup) keeps working, and because Golpo only ever deletes under the storage root, a linked part can never be deleted by an old code path. New table `linked_grants (uri TEXT PRIMARY KEY, kind TEXT NOT NULL CHECK (kind IN ('document','tree')), taken_at INTEGER NOT NULL)`. Model: `BookFile.link` (`LinkedLocation{documentUri, grantUri, displayName, modifiedAt}` or null), `LibraryBook.isLinked` (any part linked). Migration `m0002_linked_files` rebuilds `book_parts` with the new columns in drift's column order, creates `linked_grants`, bumps `LibraryDatabase.currentSchemaVersion` to 2, and is tested from a v1 fixture database with books, parts, chapters and progress (every existing part stays copied). Books already on the tablet were copied in v1 and stay copied (open question Q3).
  - Alternatives: a separate `linked_files` table (every reader would need a join; rejected); making `relative_path` nullable (touches every caller; rejected); storing absolute `/storage/emulated/0/...` paths (needs broad storage permission, not allowed by Play rules).

**L5. Delete.** `LibraryDeleter` deletes rows, feature data, the cover and the owned files exactly as today. For linked parts it deletes nothing outside the storage root: after the delete transaction commits it releases every grant in `linked_grants` that no remaining part refers to; a release that fails is recorded as a leftover and retried by `sweepLeftovers`, never blocking the delete. The confirmation for a linked book reads: 'This removes "<title>" from Golpo. The audio file stays on your device. Your place in the book and its bookmarks go too. This cannot be undone.' and the confirm button's label is 'Remove "<title>" from Golpo'. A folder states both counts ("deletes the audio files Golpo stored for 2 books; 3 linked books stay on your device"). "Remove from library" in the missing-file dialog releases the grant too.

**L6. Playback of linked files.** `LibraryBookSource` gives a linked part's `document_uri` as its location; `audio_player_port.dart` already maps it to `AudioSource.uri`, so ExoPlayer opens it with `ContentDataSource`, which seeks by positioning the descriptor's channel (cheap for a local file, so seeking in a 1 GB m4b reads the `moov` index and the target range only). Tree children are document URIs built with `DocumentsContract.buildDocumentUriUsingTree`, readable through the tree's persisted grant. Before playing, `open` checks each linked part with `DocumentAccess.stat` (grant present in `persistedGrants()` and document readable); a revoked grant or a gone document makes it a missing file (`BookSourceFailure.missingFiles`), so the existing "File missing" dialog appears. A grant revoked or a file removed while playing ends in the engine's existing load-error path, which reports the book as missing.

**L7. Missing, revoked and "Find the file".** `LibraryAvailability` checks linked parts through `DocumentAccess.stat` in batches (one `persistedGrants()` call per scan, then one query per document) instead of `File.exists`; the row says "File missing" for both a gone file and removed access (screen reader text names which). Moving a file breaks its URI (document ids of the system providers are path based), so moved and deleted look the same. "Find the file" (the existing `LibraryRelocator` action, key `missingFileLocateKey`) on a linked book opens the Files picker, verifies the pick by name or duration as today plus size, links the new document (new grant, old one released) and keeps progress, chapters and metadata; for a folder book it may pick the folder again (tree), and parts are matched by display path. Owned books keep the copy-based relocate.

**L8. Folder entry point.** "Add books" opens a bottom sheet with two choices, "Files" and "Folder" (`ListTile`s with icons, at least 44 pt tall, screen reader labels "Add audio files" and "Add a folder as one book", scrollable so it works in landscape and at 200 % text). `PluginFilePickerGateway.canPickFolder` becomes true on Android. Folder: `pickDirectory` with a persisted tree grant, `DocumentTreeLister implements DirectoryLister` over `listTree`, and the existing `FolderImporter` plan (natural sort, `cover`/`folder`/`front` image pickup read through the fd reader, subfolders become a library folder of books, disc folders merge) with every part linked under the one tree grant. A folder with no audio releases the grant again. iOS keeps the Files-only button until 2.30.

**L9. What is still copied, and why.** Share sheet and open-in (the sender grants a temporary, non-persistable URI), zip archives (the entries have no document of their own; the zip itself is read from its URI, not staged), the watched folder (its files are meant to be dropped there and then managed by Golpo; the design keeps copy-then-remember-hash), completed downloads (they are written into Golpo's storage by the download manager), and, per Q2, documents that cannot be read in place. These books are "copied" and delete removes their files. Every copy now reads straight from the source descriptor into `Books/`, so no path copies twice.

**L10. Progress and speed.** A linked import has no copy phase: the sheet's per-file stages are "Checking", "Reading details" and "Adding", the counter is files done of total ("2 of 5") and the percent is files done plus the current file's stage, not bytes. Testable bounds: a linked import of a file of any size reads at most the two 64 KiB hash windows plus what the tag, cover and chapter readers ask for (under 32 MB for the 1 GB m4b fixture built from a sparse file, asserted on the host with a counting fake in 2.29), writes no audio bytes, and on the Tab S8 a 1 GB m4b is in the library within 5 seconds of the picker closing (owner-run). A folder of VBR MP3 parts without Xing headers is read once end to end for durations; that is a read, never a write.

**L11. iOS (after Android; not built this milestone).** Same rule with security-scoped bookmarks: the document picker in open mode (`asCopy: false`), `startAccessingSecurityScopedResource` around reads and playback, bookmark data stored in `document_uri`'s place (`bookmark:` scheme pointing at a `linked_bookmarks` row), stale bookmarks refreshed, folder access through a bookmarked directory URL. Planned as tasks 2.30 and 2.31; designed when they are picked up. As built in 2.30: the bookmarks are kept by the Swift side in a store of its own (`Library/Application Support/LinkedBookmarks`, one file per picked file or folder), not in a `linked_bookmarks` table, so the data never reaches Dart, the library file or a backup, and grants keep their one meaning (what the platform side holds, `linked_grants` naming the ones to release); a file inside a picked folder is `bookmark:<id>/<path>`; a file that is only in iCloud is refused with its own reason instead of being copied (Q2 is Android's); the option stays off (`iosLinkingEnabled`) until 2.31. As built in 2.31: AVPlayer cannot open a `bookmark:` address, so on iOS a wrapper of the player (`linked_files_player.dart`) asks the Swift side for the files' paths when a list is loaded (`hold`), and access lasts until that list is replaced, fails, or the player stops; a file that is only in iCloud counts as missing for playing but is named apart ("Not downloaded") and is never downloaded by Golpo; the option is on.

### Effect on backup, duplicates and other tasks

- Backup export (1.22) writes, per linked part, `documentUri`, `grantUri`, `displayName`, `sizeBytes`, `modifiedAtMs` beside the existing fields (an added optional field, same format version; an older app ignores it and restores the part as missing). Restore (LIB-112) reconnects a linked part when its grant is still in `persistedGrants()` and the document's size and partial hash match; otherwise the book is restored as "File missing" with progress kept (after a reinstall all grants are gone, so "Find the file" is the way back).
- Duplicates: the hash scheme is unchanged, so a linked file and a copied file with the same bytes are duplicates. Replace (2.27) keeps the book id, progress and folder; the book takes the incoming parts (linked or copied); Golpo deletes only its own old copies and releases grants no part refers to any more; the user's old file is never deleted. Keep both and skip are unchanged (skip releases the grant just taken).
- Changed, not rewritten (log lines on the board): LIB-208 zip reads the picked zip from its URI through the fd reader; LIB-213 share sheet copies once from the shared URI; LIB-214 and LIB-218 use the `documents` channel's `listTree`, `stat` and grants for the Android watched folder (it still copies); LIB-112 restore reconnects linked parts as above; LIB-115 documents schema v2; LIB-315 counts linked books apart from Golpo's storage; LIB-215 adds a linked 3 GB case.

### Risks and mitigations

- [The fd reader depends on `dart:ffi` `pread` and on implementing `dart:io` interfaces] -> the adapter implements only the pinned member list, a host test runs the full golden metadata and chapter suites through real fds on macOS and Linux, and an SDK or tag-package upgrade that needs another member fails that test.
- [Silent eviction of the oldest grants at the platform limit] -> L2 budget with headroom, release of unused grants, a test against a fake with a limit of 8.
- [`android_file_picker` swallows a failed `takePersistableUriPermission`] -> the post-pick `persistedGrants()` check in L1.
- [Providers that are not local files (cloud, USB OTG, SD card) behave differently] -> `fstat` check at link time and Q2 fallback; a removed SD card shows the book as missing until it is back (no data is lost).
- [Moving or renaming a file in a file manager breaks the link] -> shown as missing with "Find the file"; folder books relink by display path inside the re-picked tree.
- [Background playback after the app process was killed] -> persisted grants survive process death and reboot; device step D5 checks it.
- [Reinstall or "Clear storage" drops every grant] -> books restore as missing; documented in the summary of the backup import.
- [Old tablet data] -> v1 books stay copied; the migration is tested from a v1 fixture and runs with the existing pre-migration copy and restore.

### Device-only checks (to add to `docs/first-device-test.md` by the owner; not edited here)

- D1. Pick one 1 GB m4b with Files: the book appears within 5 seconds; Settings > Apps > Golpo > Storage does not grow by 1 GB.
- D2. Pick 3 mp3 files in one selection: 3 books; play each; seek to the end and back in the m4b.
- D3. The reader path: metadata, cover and chapters of a linked m4b match the same file imported by share sheet (proves the fd reader; if it fails, note the Android version and provider).
- D4. Add books > Folder: pick a folder of numbered mp3 parts with a `cover.jpg`: one book, parts in natural order, cover shown; a folder with two subfolders gives a library folder with two books.
- D5. Force-stop Golpo, reboot the tablet, open Golpo: linked books still play, in the background with the media notification.
- D6. Rename a linked file in the Files app: the book shows "File missing"; "Find the file" relinks it and the position is kept.
- D7. Delete a linked book: the confirmation says the file stays; after confirming, the file is still in the Files app.
- D8. Share an m4a from the Files app to Golpo (once LIB-213 lands): it is copied (storage grows) and deleting it frees the space.
- D9. Landscape: the Files/Folder sheet is fully usable; TalkBack reads both choices.

### Owner answers (2026-12-16)

- Q1. At the grant limit further single files are refused with a hint to add the folder; they are not copied.
- Q2. A picked document that cannot be read in place (cloud, pipe, virtual) is copied automatically and the summary says so.
- Q3. Books copied before this change stay copied; no re-link action is offered.
