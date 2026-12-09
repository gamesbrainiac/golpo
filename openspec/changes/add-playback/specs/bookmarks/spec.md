# Spec Delta

## Purpose

Defines bookmarks: saved positions in a book, added by the user or automatically, that can be listed, jumped to, annotated, deleted and exported.

## ADDED Requirements

### Requirement: Add a bookmark
The system SHALL add a bookmark at the current position of the playing book with an optional note, showing the book, chapter and time, and SHALL confirm to the user, including for screen readers.

#### Scenario: Add without note
- **GIVEN** a book is at 1:02:10 in chapter 5
- **WHEN** the user taps add bookmark
- **THEN** a bookmark at 1:02:10 is saved and a confirmation appears

#### Scenario: Add with note
- **WHEN** the user adds a bookmark with the note "Great quote"
- **THEN** the bookmark is saved with that note

#### Scenario: Duplicate position
- **GIVEN** a manual bookmark exists at 1:02:10
- **WHEN** the user adds another at the same second
- **THEN** no duplicate is created and the existing one is shown

### Requirement: Automatic bookmarks
The system SHALL create automatic bookmarks, labelled as such, when playback starts and when the user skips or seeks by more than the skip interval, keeping the latest 20 per book, and SHALL let the user turn each behaviour off.

#### Scenario: Bookmark on play
- **GIVEN** automatic bookmark on play is enabled
- **WHEN** the user starts playback at 10:00
- **THEN** an automatic bookmark at 10:00 is added

#### Scenario: Bookmark before a long seek
- **GIVEN** automatic bookmark on skip is enabled
- **WHEN** the user scrubs from 10:00 to 50:00
- **THEN** an automatic bookmark at 10:00 is added

#### Scenario: Limit per book
- **GIVEN** a book has 20 automatic bookmarks
- **WHEN** another is created
- **THEN** the oldest automatic bookmark is removed and manual bookmarks are untouched

#### Scenario: Disabled
- **GIVEN** automatic bookmarks are off
- **WHEN** the user starts playback
- **THEN** no bookmark is created

### Requirement: Bookmark list
The system SHALL list the bookmarks of the current book newest position first or by position, separating manual from automatic, with note, chapter and time, and an empty state when there are none.

#### Scenario: Show the list
- **GIVEN** a book with two manual and three automatic bookmarks
- **WHEN** the user opens bookmarks
- **THEN** both groups are shown with their items

#### Scenario: Empty state
- **GIVEN** a book without bookmarks
- **WHEN** the user opens bookmarks
- **THEN** an empty state explains how to add one

#### Scenario: Accessible rows
- **GIVEN** a screen reader is on
- **WHEN** a row is focused
- **THEN** it reads the note, chapter and time, with at least 44 point targets

### Requirement: Jump to a bookmark
The system SHALL seek to the position of a bookmark when it is selected and continue playing if it was playing.

#### Scenario: Jump while playing
- **GIVEN** a book is playing
- **WHEN** the user taps a bookmark at 20:00
- **THEN** playback continues from 20:00

#### Scenario: Bookmark beyond the book
- **GIVEN** a bookmark beyond the current book duration after a file change
- **WHEN** the user taps it
- **THEN** the position is clamped to the end and the user is told

### Requirement: Edit a note
The system SHALL let the user add, change or clear the note of any bookmark.

#### Scenario: Edit note
- **WHEN** the user changes a note to "Revisit"
- **THEN** the list shows "Revisit"

#### Scenario: Convert an automatic bookmark
- **GIVEN** an automatic bookmark
- **WHEN** the user adds a note to it
- **THEN** it becomes a manual bookmark and is no longer pruned

### Requirement: Delete bookmarks
The system SHALL delete a bookmark by swipe or action, with an undo for 5 seconds, and SHALL remove all bookmarks of a book when the book is deleted.

#### Scenario: Delete with undo
- **WHEN** the user deletes a bookmark and taps undo within 5 seconds
- **THEN** the bookmark is restored

#### Scenario: Book deleted
- **GIVEN** a book with bookmarks
- **WHEN** the book is deleted from the library
- **THEN** its bookmarks no longer exist

### Requirement: Export bookmarks
The system SHALL export the bookmarks of a book as a plain text file listing book title, time, chapter and note, shared through the system share sheet.

#### Scenario: Export
- **GIVEN** a book with three bookmarks
- **WHEN** the user taps export
- **THEN** the share sheet offers a text file with three entries

#### Scenario: Nothing to export
- **GIVEN** a book without bookmarks
- **WHEN** the user opens the menu
- **THEN** export is disabled

### Requirement: Automatic bookmark settings
The system SHALL offer in Settings one switch for automatic bookmarks on play and one for automatic bookmarks on long skips, each labelled and at least 44 points, kept across restarts.

#### Scenario: Turn off on play
- **WHEN** the user turns off automatic bookmarks on play and restarts the app
- **THEN** the switch is still off and starting playback creates no bookmark

### Requirement: Backup and restore of playback data
The system SHALL add bookmarks and playback settings as optional sections of the library backup and restore them with the books they belong to.

#### Scenario: Restore bookmarks
- **GIVEN** a backup with bookmarks for a book
- **WHEN** the backup is imported and the book exists
- **THEN** the bookmarks are restored for that book

#### Scenario: Bookmarks of a missing book
- **GIVEN** a backup entry for a book that is marked "File missing"
- **WHEN** it is restored
- **THEN** its bookmarks are restored with it
