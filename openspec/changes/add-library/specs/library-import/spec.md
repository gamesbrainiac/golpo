# Spec Delta

## Purpose

Defines how audio content enters the Golpo library from the system file picker, share sheet, watched folder, folders, zip archives and completed downloads, including metadata extraction, duplicate handling, errors and progress.

## ADDED Requirements

### Requirement: Import audio files with the system file picker
The system SHALL let the user pick one or more audio files with the system file picker and add each as a book. Supported formats are mp3, m4a, m4b, opus, flac, wav and aac. The add button SHALL offer two choices, "Files" and "Folder".

#### Scenario: Pick a single supported file
- **WHEN** the user taps the add button and picks one mp3 file
- **THEN** a book for that file appears in the library

#### Scenario: Pick several files at once
- **WHEN** the user picks three m4b files in one selection
- **THEN** three separate books appear in the library

#### Scenario: Cancel the picker
- **WHEN** the user dismisses the file picker without choosing a file
- **THEN** the library is unchanged and no error is shown

#### Scenario: Add button is accessible
- **WHEN** a screen reader focuses the add button
- **THEN** it announces "Add books" and its tap target is at least 44pt

#### Scenario: Add books offers Files and Folder
- **WHEN** the user taps the add button
- **THEN** the choices "Files" and "Folder" are offered, each with a screen reader label and a tap target of at least 44pt

#### Scenario: Add books choice in landscape
- **GIVEN** the tablet is in landscape
- **WHEN** the user taps the add button
- **THEN** both choices are fully visible and can be tapped

### Requirement: Local imports are linked in place
The system SHALL add files chosen with the system file picker or the folder picker without copying them: the book plays from where the file is, and Golpo keeps permanent read access to it (Android persisted document access, iOS security-scoped bookmark). Import SHALL still read metadata, cover and content hash. There is no per-import choice. Share sheet, open-in, zip, watched-folder and download imports are copied.

#### Scenario: Picked file is linked in place
- **WHEN** the user picks one m4b file
- **THEN** a book is added whose file is the picked document and no copy of the audio is written to Golpo's storage

#### Scenario: Access is kept after restart
- **GIVEN** a picked file was linked
- **WHEN** the app restarts
- **THEN** Golpo still holds read access to the file and the book is still linked to it

#### Scenario: Linked book opens for playback
- **WHEN** a linked book is opened in the player
- **THEN** the player receives the document reference of each part, not a copy

#### Scenario: Linked import reads only what it needs
- **GIVEN** a 1 GB m4b with title, author, cover and chapters
- **WHEN** it is linked
- **THEN** its title, author, cover, chapters and content hash are stored and less than 32 MB of the file is read

#### Scenario: Linked import is quick on the reference tablet
- **GIVEN** a 1 GB m4b on the Galaxy Tab S8
- **WHEN** the user picks it with "Files"
- **THEN** the book is in the library within 5 seconds of the picker closing

#### Scenario: Cancel a linked import
- **WHEN** the user cancels during the third of five linked files
- **THEN** the remaining files are not added, the access taken for them is released and the first two books remain

#### Scenario: Picked file that cannot be read in place
- **WHEN** a picked document is not a local file that can be read in place, such as a cloud document
- **THEN** it is copied into Golpo's storage and the summary says it was copied

#### Scenario: Access limit reached
- **GIVEN** Golpo holds as many file grants as the platform keeps, less the reserved headroom
- **WHEN** the user picks another single file
- **THEN** the file is not added, the summary suggests adding its folder instead and no earlier book loses access

### Requirement: Import via share sheet and open-in
The system SHALL accept audio files handed to the app from other apps through the share sheet or "open in" and import them.

#### Scenario: Share a file from another app
- **WHEN** the user shares an m4a file to Golpo from another app
- **THEN** Golpo opens, imports the file and shows it in the library

#### Scenario: Share while the app is already running
- **WHEN** a file is shared to Golpo while a book list is on screen
- **THEN** the file is imported and the list updates without leaving the current tab

#### Scenario: Shared file is copied
- **WHEN** the user shares an m4a file to Golpo from another app
- **THEN** the book's audio is a copy in Golpo's storage

#### Scenario: Shared file of unsupported type
- **WHEN** a pdf file is shared to Golpo
- **THEN** nothing is added and the user sees a message that the format is not supported

### Requirement: Import from the watched documents folder
The system SHALL watch a folder and import audio files placed there, including files copied while the app was closed. On iOS the folder is the app Documents folder. On Android it is a folder the user chooses once with the system folder picker; access is kept until the user changes it.

#### Scenario: File dropped while app is closed
- **GIVEN** the app is not running
- **WHEN** the user copies an mp3 into the watched folder and launches the app
- **THEN** the file is imported and appears in the library

#### Scenario: File dropped while app is running
- **WHEN** a file appears in the documents folder while the app is in the foreground
- **THEN** it is imported within a few seconds without a restart

#### Scenario: File still being copied
- **WHEN** a file in the documents folder is still growing in size
- **THEN** the system waits until its size is stable before importing it

#### Scenario: Imported source is not re-imported
- **WHEN** an imported file has been copied into the app library storage
- **THEN** it is removed from the watched folder, or remembered by content hash when it cannot be removed, and is not imported again on the next launch

#### Scenario: Android folder chosen
- **GIVEN** Android and no watched folder yet
- **WHEN** the user picks a folder in Settings with the system folder picker
- **THEN** audio files in that folder are imported and the choice is kept after restart

#### Scenario: Android without a chosen folder
- **GIVEN** Android and no watched folder has been chosen
- **WHEN** the app launches
- **THEN** nothing is scanned and no error is shown

#### Scenario: Android folder access revoked
- **GIVEN** the user removed access to the chosen folder
- **WHEN** the app launches
- **THEN** the watcher is off and Settings offers to choose a folder again

### Requirement: Import a folder as one book
The system SHALL import a folder of audio files as a single multi-file book whose parts are ordered by natural sort of file name. A folder chosen with the system folder picker is linked in place: Golpo keeps one access grant for the folder and plays the parts from it.

#### Scenario: Pick a folder on Android
- **GIVEN** Android
- **WHEN** the user taps the add button, chooses "Folder" and picks a folder of audio files
- **THEN** one book for that folder appears in the library

#### Scenario: Cancel the folder picker
- **WHEN** the user chooses "Folder" and dismisses the folder picker
- **THEN** the library is unchanged and no error is shown

#### Scenario: Folder is linked in place
- **WHEN** a folder of three mp3 files is imported with the folder picker
- **THEN** one book with three parts is added, the parts are read from the folder, no audio is copied and Golpo holds one access grant for the folder

#### Scenario: Numeric ordering
- **WHEN** a folder containing "Part 2.mp3", "Part 10.mp3" and "Part 1.mp3" is imported
- **THEN** the book plays parts in the order Part 1, Part 2, Part 10

#### Scenario: Folder with non-audio files
- **WHEN** a folder with audio files and a cover.jpg is imported
- **THEN** the audio files become parts and cover.jpg is used as the cover if the audio has none

#### Scenario: Folder containing no audio
- **WHEN** a folder with no supported audio files is imported
- **THEN** no book is created and the user sees a message that no audio was found

#### Scenario: Folder with subfolders
- **WHEN** a folder containing subfolders that each hold audio files is imported
- **THEN** a library folder is created with one book per subfolder

### Requirement: Import zip archives
The system SHALL extract zip archives and import the contained audio as a book, or as a folder of books when the archive holds several top-level folders.

#### Scenario: Zip of one book
- **WHEN** the user imports a zip containing ten mp3 files
- **THEN** one multi-file book with ten parts is added

#### Scenario: Zip with unsafe paths
- **WHEN** a zip contains an entry whose path escapes the extraction directory
- **THEN** that entry is skipped, the rest is imported and the user is told one entry was skipped

#### Scenario: Corrupt or password-protected zip
- **WHEN** a zip cannot be read
- **THEN** nothing is added, partial extracted files are removed and the user sees the file name with the reason

#### Scenario: Not enough free space
- **WHEN** the free space is smaller than the extracted size
- **THEN** extraction does not start and the user is told how much space is needed

### Requirement: Read embedded metadata
The system SHALL read title, author, cover image, chapters and duration from imported files and store them with the book.

#### Scenario: Tagged file
- **WHEN** an m4b with title, author, cover and chapter markers is imported
- **THEN** the book shows that title, author and cover and exposes its chapters

#### Scenario: Untagged file
- **WHEN** a file with no tags is imported
- **THEN** the title is the file name without extension, the author is empty and a typographic fallback cover is used

#### Scenario: Multi-file book duration
- **WHEN** a folder of three parts is imported
- **THEN** the book duration is the sum of the part durations

#### Scenario: Non-UTF-8 or malformed tags
- **WHEN** a file has tags in an unreadable encoding
- **THEN** the import succeeds and falls back to the file name for the title

### Requirement: Detect duplicates
The system SHALL detect when an incoming file matches a book already in the library and let the user skip it, keep both or replace it.

#### Scenario: Same file imported twice
- **GIVEN** a file has been imported
- **WHEN** the identical file is imported again
- **THEN** the user is asked to skip, keep both or replace

#### Scenario: Choose skip
- **WHEN** the user chooses skip on a duplicate
- **THEN** no new book is added and existing progress is untouched

#### Scenario: Replace keeps progress
- **WHEN** the user chooses replace on a duplicate
- **THEN** the file content is updated and the playback position and folder placement are kept

#### Scenario: Replace a linked book
- **GIVEN** a linked book
- **WHEN** a file with the same content is picked again and the user chooses replace
- **THEN** the book links the new file, keeps its position and folder, access to the old file is released and the old file is not deleted

#### Scenario: Batch with many duplicates
- **WHEN** five duplicates occur in one import
- **THEN** the user can apply one choice to all of them

### Requirement: Report unsupported and corrupt files
The system SHALL reject unsupported or unreadable files with a specific reason and SHALL NOT add a partial book.

#### Scenario: Unsupported extension
- **WHEN** a txt file is part of an import
- **THEN** it is skipped and the summary lists it as unsupported

#### Scenario: Corrupt audio
- **WHEN** an mp3 with an unreadable header is imported
- **THEN** no book is added and the summary names the file with the reason "unreadable audio"

#### Scenario: Mixed batch
- **WHEN** a batch holds two good files and one corrupt file
- **THEN** the two good files are imported and the summary lists the one failure

#### Scenario: Summary is accessible
- **WHEN** the import summary appears
- **THEN** a screen reader announces the counts of imported and failed files

### Requirement: Show import progress and allow cancel
The system SHALL show per-import progress and let the user cancel one import or the whole batch.

#### Scenario: Progress for a large import
- **WHEN** a batch is importing
- **THEN** a progress indicator shows the current file and a completed count out of total

#### Scenario: Cancel mid-import
- **WHEN** the user cancels during the third of five files that are being copied
- **THEN** the remaining files are not imported, the partially copied file is removed and the first two books remain

#### Scenario: Progress for a linked import
- **WHEN** a batch of linked files is being added
- **THEN** the progress indicator shows the current file and a completed count out of total and no copying step

#### Scenario: Progress is shown as soon as the picker closes
- **WHEN** the system picker closes with files chosen while their access grants are still being checked
- **THEN** the "Importing books" sheet shows "Getting ready" within 200 ms, a screen reader announces it, and Cancel stops the import and releases the grants already taken

#### Scenario: Progress is accessible
- **WHEN** a screen reader focuses the progress indicator
- **THEN** it announces the percent complete and the cancel control is at least 44pt

#### Scenario: App sent to background
- **WHEN** the app is backgrounded during an import
- **THEN** the import continues or resumes on return without re-importing finished files

### Requirement: Keep the UI responsive on very large files
The system SHALL perform copying (for copied imports), hashing, extraction and metadata reading off the UI thread so that a file over 2 GB does not freeze the UI.

#### Scenario: Importing a 3 GB file
- **WHEN** a 3 GB m4b is being imported
- **THEN** the library list remains scrollable and tabs remain switchable

#### Scenario: Memory stays bounded
- **WHEN** a very large file is imported
- **THEN** it is processed in chunks and never fully loaded into memory

#### Scenario: Out of storage mid-copy
- **WHEN** the device runs out of storage during a copy
- **THEN** the import stops, partial files are removed and the user is told storage is full

### Requirement: Single import entry point for completed downloads
The system SHALL expose one import entry point that the download manager calls when a download completes. It takes the book id the manager assigned at enqueue and an idempotency key, adds the book to the library and records its source.

#### Scenario: Completed download is added
- **WHEN** a download of a book from source "librivox" completes
- **THEN** the book appears in the library with source label "librivox" and its download link recorded

#### Scenario: Download goes through the same checks
- **WHEN** a completed download duplicates an existing book
- **THEN** the same duplicate handling as for a picked file is applied

#### Scenario: Download keeps its book id
- **GIVEN** a book id was assigned at enqueue and positions and bookmarks were stored under it
- **WHEN** the download completes
- **THEN** the library book has that id and keeps those positions and bookmarks

#### Scenario: Repeated hand-off is idempotent
- **WHEN** the same idempotency key is submitted twice
- **THEN** one book exists and the second call returns the first result

#### Scenario: Download with supplied metadata
- **WHEN** a download supplies a title, author and a cover image file
- **THEN** these fill gaps left by missing embedded tags and never overwrite embedded tags

#### Scenario: Download file is corrupt
- **WHEN** a completed download is unreadable
- **THEN** it is not added and the caller receives a failure with the reason

### Requirement: Imports work offline
The system SHALL perform every import path without network access.

#### Scenario: Import in airplane mode
- **GIVEN** the device is offline
- **WHEN** the user imports a file with the picker
- **THEN** the book is added with all embedded metadata and no network error appears
