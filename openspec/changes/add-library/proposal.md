# Proposal

## Why

With the foundation in place, Golpo still cannot hold a single audiobook. The local library is the core of the product and the landing point for everything plugins later download. It must reach parity with BookPlayer's library so that playback and plugin changes have real books to work with.

## What Changes

- Add an import pipeline for audio files (mp3, m4a, m4b, opus, flac, wav, aac) from the system file picker, the share sheet / "open in", and a watched app documents folder, including folders as multi-file books and zip archives.
- Read embedded metadata (title, author, cover, chapters, duration), detect duplicates, report unsupported or corrupt files, and show progress with cancel, without blocking the UI on very large files.
- Define the single entry point "a completed download is added to the library with its source recorded", which the download manager calls with a pre-assigned book id and an idempotency key.
- Add the Library tab content: books and nested folders, bound books, sorting, filtering, search, mark finished, reset progress, rename, metadata and cover editing, delete with file removal, multi-select, continue-listening card, empty state, storage per book.
- Persist the library, playback positions and settings across restarts and upgrades with schema migrations, relative file references, missing-file recovery, and a versioned backup export/import with optional sections other features add.
- Offer registration of feature-owned tables and backup sections, store the playback fields (pause time, per-book speed, last played) and define the `BookLauncher` interface that the player implements.
- Watch the Documents folder on iOS and a user-chosen folder on Android, support landscape on every library screen, and keep audio out of platform cloud backups.

Out of scope: playback engine, player UI and position writing logic (add-playback; this change only stores and displays positions), plugins, search catalogues and download execution, cloud sync, iCloud or Drive backup, CarPlay and Android Auto, widgets, DRM handling.

## Capabilities

### New Capabilities
- `library-import`: getting audio into the library from pickers, share, watched folder, folders, zips and completed downloads, with metadata, duplicates, errors and progress.
- `library-organization`: browsing and managing books and folders in the Library tab, including sort, filter, search, editing and deletion.
- `library-persistence`: durable storage of library data, schema migration, stable file references, missing-file recovery and backup export/import.

### Modified Capabilities

None.

## Impact

- New: `packages/golpo_core/` (library domain, import pipeline, metadata reader interface, migrations), `app/` (Library tab, import UI, platform glue for share/open-in and documents folder), `features/library-import/`, `features/library-organization/`, `features/library-persistence/`.
- New dependencies: Drift/SQLite, a file picker, an archive reader, a tag/metadata reader.
- Requires the bootstrap-foundation change complete (app shell, BDD harness, quality gates).
- Platform config: iOS document types and file sharing, Android intent filters.
