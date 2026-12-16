# Spec Delta

## Purpose

Defines durable storage of the library, playback positions and settings, upgrade-safe file references, schema migration, recovery from missing files and backup export/import.

## ADDED Requirements

### Requirement: Library survives restart
The system SHALL persist books, folders, order, metadata edits, progress and finished state so they are identical after the app is closed and reopened.

#### Scenario: Restart keeps the library
- **GIVEN** a library with nested folders and edited titles
- **WHEN** the app is force-quit and relaunched
- **THEN** the same structure, titles and order are shown

#### Scenario: Crash during write
- **WHEN** the app is killed while a library change is being saved
- **THEN** on relaunch the library reflects either the whole change or none of it

### Requirement: Playback positions are stored
The system SHALL store the last position for each book and each part, and the last played time, and make them available to the library UI.

#### Scenario: Position stored
- **WHEN** a position of 1h 02m is recorded for a book
- **THEN** after restart the book shows the matching progress percent

#### Scenario: Position beyond duration
- **WHEN** a stored position exceeds the book duration, for example after a file was replaced
- **THEN** it is clamped to the duration

#### Scenario: Position write is cheap
- **WHEN** positions are recorded every few seconds
- **THEN** the library list does not visibly stutter

### Requirement: Playback state stored with each book
The system SHALL store, per book, the finished flag with the position before it was finished, the time playback last paused, an optional per-book playback speed and the last played time, and SHALL answer which book was played last.

#### Scenario: Last played book
- **GIVEN** book A was played after book B
- **WHEN** the last played book is requested
- **THEN** book A is returned

#### Scenario: Per-book speed and pause time persist
- **GIVEN** book A has speed 1.5x and was paused at 10:00 two hours ago
- **WHEN** the app is restarted
- **THEN** the speed and the pause time are still stored

#### Scenario: Unfinish restores the position
- **GIVEN** a book was marked finished at 10:00
- **WHEN** it is marked unfinished
- **THEN** its position is 10:00 again

### Requirement: Settings survive restart and upgrade
The system SHALL persist user settings (sort, filter, theme and library preferences) across restarts and upgrades.

#### Scenario: Setting persists
- **WHEN** the user changes the theme and relaunches
- **THEN** the theme is retained

#### Scenario: Theme chosen before this version
- **GIVEN** the user chose the theme mode with the app shell setting before the settings store existed
- **WHEN** the app first starts with the settings store
- **THEN** the same theme mode is kept and stored in the settings store

#### Scenario: Unknown setting after downgrade
- **WHEN** the store contains a setting key the app does not know
- **THEN** it is ignored and kept intact

### Requirement: Versioned schema with migrations
The system SHALL version its database schema and migrate older data forward on launch without losing data.

#### Scenario: Upgrade from previous schema
- **GIVEN** a database at the previous schema version with books and positions
- **WHEN** the new app version launches
- **THEN** the schema is migrated and all books and positions are intact

#### Scenario: Migration backup
- **WHEN** a migration is about to run
- **THEN** a copy of the database is kept until the migration succeeds

#### Scenario: Migration fails
- **WHEN** a migration throws an error
- **THEN** the original database is restored, the app starts in read-only recovery mode and the user is told what happened

#### Scenario: Newer database than app
- **WHEN** the database is from a newer app version
- **THEN** the app does not modify it and tells the user to update

### Requirement: Feature-owned tables
The system SHALL let other features register their own tables and migrations in the same ordered, pre-backed-up migration sequence, and SHALL remove a book's rows in those tables when the book is deleted.

#### Scenario: Registered table migrates
- **GIVEN** a feature registered a table at schema version 2
- **WHEN** a version 1 database is opened
- **THEN** the table is created by the same migration run and a failure restores the original database

#### Scenario: Book deletion cascades
- **GIVEN** a feature table holds rows for a book
- **WHEN** the book is deleted
- **THEN** those rows no longer exist

### Requirement: File references are relative
The system SHALL store the location of a copied file relative to the app storage root, so that it remains valid after app updates and container path changes. A linked file SHALL be stored by its platform document reference (Android document URI, iOS bookmark) together with the grant that covers it, its display name, size and modified time, and never by an absolute path.

#### Scenario: Linked file reference is stored
- **WHEN** a book is linked
- **THEN** each part stores its document reference, the covering grant, display name, size and modified time, and no absolute path

#### Scenario: Books copied before linking stay copied
- **GIVEN** a database from the schema version before linked files, holding books with parts, chapters and positions
- **WHEN** the app with linked files launches
- **THEN** the schema is migrated, every book, part, chapter and position is intact and every part is recorded as copied

#### Scenario: Container path changes
- **GIVEN** books were imported when the app container had one absolute path
- **WHEN** the app launches after an update that changes that path
- **THEN** all books still resolve to their files

#### Scenario: Path traversal in stored data
- **WHEN** a stored relative path contains ".."
- **THEN** it is rejected and treated as a missing file

### Requirement: Recover from missing files
The system SHALL detect books whose files are missing on disk, including linked files that were moved or deleted outside Golpo or whose access was removed, and give the user recovery choices without losing progress.

#### Scenario: Missing file flagged
- **WHEN** a book's file has been deleted outside the app
- **THEN** its row shows a "File missing" state and a screen reader announces it

#### Scenario: Relocate the file
- **WHEN** the user picks a replacement file for a missing book
- **THEN** the book is reconnected and keeps its progress and metadata

#### Scenario: Remove the entry
- **WHEN** the user chooses to remove a missing book
- **THEN** its entry and progress are deleted

#### Scenario: Some parts missing
- **WHEN** one part of a multi-file book is missing
- **THEN** the book is flagged partial and available parts remain listed

#### Scenario: Linked file moved or deleted
- **WHEN** a linked file is moved or deleted outside Golpo
- **THEN** the book is flagged missing and keeps its progress

#### Scenario: Access to a linked file removed
- **WHEN** Golpo's access to a linked file was removed
- **THEN** the book is flagged missing and keeps its progress

#### Scenario: Open a linked book whose access was removed
- **GIVEN** Golpo's access to a linked book's file was removed
- **WHEN** the book is opened for playback
- **THEN** it is not played and the opening fails as missing files

#### Scenario: Find a linked file again
- **WHEN** the user chooses "Find the file" for a missing linked book and picks the file at its new place
- **THEN** the book links the picked file, keeps its progress and metadata, and the access to the old place is released

#### Scenario: Find the file shows progress as soon as the picker closes
- **WHEN** the user picks the file for a missing linked book and its access grant is still being checked
- **THEN** a "Getting ready" dialog with Cancel is on screen until the file is linked, and Cancel links nothing and releases the grant

#### Scenario: Check does not block launch
- **WHEN** the library holds many books
- **THEN** the missing-file check runs in the background and the list appears immediately

### Requirement: Export a library backup
The system SHALL export library data (books metadata, folders, order, positions, settings) and the optional sections other features register, such as bookmarks and playback settings, to one versioned backup file. Audio files are not included.

#### Scenario: Export
- **WHEN** the user chooses "Export library data"
- **THEN** a backup file is produced and offered through the share sheet

#### Scenario: Optional sections are included
- **GIVEN** the bookmarks feature registered a backup section
- **WHEN** the user exports
- **THEN** the backup file contains that section beside the library data

#### Scenario: Linked books are exported by reference
- **WHEN** the user exports a library that holds a linked book
- **THEN** the backup holds each linked part's document reference, display name, size and content hash and no audio

#### Scenario: Export with an empty library
- **WHEN** the library is empty
- **THEN** the export still succeeds with settings only

#### Scenario: Export fails
- **WHEN** writing the backup fails for lack of space
- **THEN** the user sees an error and no partial file is left

### Requirement: Import a library backup
The system SHALL restore library data from a backup file and reconnect entries to audio files that exist on the device.

#### Scenario: Restore on same device
- **WHEN** the user imports a backup and the audio files are present
- **THEN** folders, order, progress and settings are restored and books are linked to their files

#### Scenario: Restore with missing audio
- **WHEN** a backup entry has no matching audio file
- **THEN** the entry is restored as "File missing" with progress kept

#### Scenario: Restore a linked book with access kept
- **GIVEN** a backup holds a linked book and Golpo still holds access to its file with the same size and content
- **WHEN** the user imports the backup
- **THEN** the book is linked to that file again

#### Scenario: Restore a linked book without access
- **GIVEN** a backup holds a linked book and Golpo holds no access to its file
- **WHEN** the user imports the backup
- **THEN** the book is restored as "File missing" with progress kept

#### Scenario: Merge or replace
- **WHEN** the library is not empty
- **THEN** the user chooses merge or replace and replace requires confirmation

#### Scenario: Invalid backup file
- **WHEN** the chosen file is not a valid backup
- **THEN** nothing changes and the user sees that the file is not a Golpo backup

#### Scenario: Backup from a newer version
- **WHEN** the backup was made by a newer format version
- **THEN** the import is refused with an update message

#### Scenario: Backup with an unknown section
- **GIVEN** a backup of the same format version holds a section this app does not know
- **WHEN** the user imports it
- **THEN** the known data is restored, the unknown section is skipped and the user is told it was skipped

### Requirement: Data stays on device
The system SHALL keep library data local and exclude audio from automatic cloud backup unless the user exports it.

#### Scenario: No network use
- **WHEN** the library is saved, loaded, exported or restored
- **THEN** no network request is made

#### Scenario: Audio excluded from platform backup
- **WHEN** the platform makes an automatic cloud backup of the app
- **THEN** the audio and cover storage directories are excluded from it

#### Scenario: Backup export is accessible
- **WHEN** a screen reader focuses the export and import controls
- **THEN** each has a descriptive label and a tap target of at least 44pt

### Requirement: Stable book identity
The system SHALL give every book a stable identifier that does not change on rename, move, relocation or restore.

#### Scenario: Identity survives rename and move
- **WHEN** a book is renamed and moved to another folder
- **THEN** its identifier and progress are unchanged

#### Scenario: Identity survives backup restore
- **WHEN** a backup is restored
- **THEN** books keep the identifiers they had when exported

### Requirement: Library scales to large collections
The system SHALL load the library list without reading every book into memory, so that a library of 5,000 books opens quickly.

#### Scenario: Large library opens
- **GIVEN** a library of 5,000 books
- **WHEN** the Library tab is opened
- **THEN** the first screen of rows is shown within one second and scrolling is smooth

#### Scenario: Search on a large library
- **WHEN** the user searches in a library of 5,000 books
- **THEN** results update without blocking typing
