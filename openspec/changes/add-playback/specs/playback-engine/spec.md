# Spec Delta

## Purpose

Defines how Golpo plays an audiobook: transport, a continuous timeline over one or many files, chapters, speed, smart rewind, queueing and durable position, so a listener can always resume exactly where they stopped.

## ADDED Requirements

### Requirement: Play, pause and resume
The system SHALL start playback of a chosen book from its saved position and SHALL toggle between playing and paused on request. A book with no saved position SHALL start at 0:00.

#### Scenario: Resume from saved position
- **GIVEN** a book with a saved position of 12:34
- **WHEN** the user taps play
- **THEN** playback starts at 12:34

#### Scenario: Pause keeps position
- **GIVEN** a book is playing
- **WHEN** the user pauses
- **THEN** playback stops and the position is unchanged

#### Scenario: New book starts at the beginning
- **GIVEN** a book that has never been played
- **WHEN** the user taps play
- **THEN** playback starts at 0:00

### Requirement: Seek and scrub
The system SHALL let the user seek to any position in the book timeline, including while paused, and SHALL clamp the target to the range from 0:00 to the book duration.

#### Scenario: Scrub while playing
- **GIVEN** a book is playing
- **WHEN** the user drags the scrubber to 30:00
- **THEN** playback continues from 30:00

#### Scenario: Seek beyond the end is clamped
- **GIVEN** a book of duration 5:00:00
- **WHEN** a seek to 6:00:00 is requested
- **THEN** the position becomes 5:00:00 and the end-of-book behaviour applies

#### Scenario: Seek while paused
- **GIVEN** a book is paused
- **WHEN** the user seeks to 10:00
- **THEN** the position becomes 10:00 and playback stays paused

### Requirement: Configurable skip intervals
The system SHALL provide skip back and skip forward actions with defaults of 15 seconds back and 30 seconds forward, and SHALL let the user choose each interval in settings. Skips SHALL cross file and chapter boundaries and SHALL clamp at the start and end of the book.

#### Scenario: Default skip back
- **GIVEN** default settings and position 1:00:00
- **WHEN** the user taps skip back
- **THEN** the position becomes 0:59:45

#### Scenario: Custom skip forward
- **GIVEN** the forward interval is set to 45 seconds and position 1:00:00
- **WHEN** the user taps skip forward
- **THEN** the position becomes 1:00:45

#### Scenario: Skip back at the start
- **GIVEN** position 0:05
- **WHEN** the user taps skip back
- **THEN** the position becomes 0:00

### Requirement: Multi-file books as one timeline
The system SHALL present a book made of several files as one continuous timeline, with position and duration measured across all files, and SHALL move between files without an audible gap or user action.

#### Scenario: Continuous playback across files
- **GIVEN** a book of three files and playback near the end of file one
- **WHEN** file one ends
- **THEN** file two starts and the book position keeps increasing without reset

#### Scenario: Seek into a later file
- **GIVEN** a book whose second file starts at 1:00:00
- **WHEN** the user seeks to 1:10:00
- **THEN** file two plays from its 10:00 offset

#### Scenario: File durations disagree with metadata
- **GIVEN** a file whose decoded duration differs from its stored duration
- **WHEN** playback reaches the end of that file
- **THEN** the next file starts and the timeline is corrected to the decoded duration

### Requirement: Chapter navigation
The system SHALL expose the chapters of a book and SHALL support previous chapter, next chapter, jumping to any chapter from a list, and per-chapter elapsed and total time. Previous chapter SHALL restart the current chapter when more than 3 seconds into it, otherwise go to the preceding chapter.

#### Scenario: Next chapter
- **GIVEN** playback is in chapter 2 of 10
- **WHEN** the user taps next chapter
- **THEN** playback starts at the beginning of chapter 3

#### Scenario: Previous chapter restarts first
- **GIVEN** playback is 20 seconds into chapter 4
- **WHEN** the user taps previous chapter
- **THEN** playback restarts at the beginning of chapter 4

#### Scenario: Previous chapter within 3 seconds
- **GIVEN** playback is 2 seconds into chapter 4
- **WHEN** the user taps previous chapter
- **THEN** playback starts at the beginning of chapter 3

#### Scenario: Book without chapters
- **GIVEN** a book with no chapter metadata
- **WHEN** the book is opened
- **THEN** each file is treated as a chapter named after the file, or the whole book is one chapter when it has a single file

### Requirement: Remaining time
The system SHALL report time remaining in the current chapter and in the book, divided by the current playback speed, and SHALL update the values as speed or position changes.

#### Scenario: Remaining time adjusted for speed
- **GIVEN** 60:00 remain in the book and speed is 2.0×
- **WHEN** the remaining time is shown
- **THEN** it reads 30:00

#### Scenario: Speed change updates remaining time
- **GIVEN** 30:00 remain in the chapter at 1.0×
- **WHEN** the user sets speed to 1.5×
- **THEN** remaining chapter time reads 20:00

### Requirement: Playback speed
The system SHALL support playback speed from 0.5× to 4.0× in steps of 0.05, SHALL keep the pitch of speech natural, and SHALL allow a per-book speed and a global default. A book without its own speed SHALL use the global default.

#### Scenario: Set speed in 0.05 steps
- **WHEN** the user sets speed to 1.35×
- **THEN** playback runs at 1.35×

#### Scenario: Out-of-range speed is clamped
- **WHEN** a speed of 5.0× is requested
- **THEN** speed becomes 4.0×

#### Scenario: Per-book speed overrides the default
- **GIVEN** the global default is 1.0× and book A is set to 1.5×
- **WHEN** book A is played and then book B
- **THEN** book A plays at 1.5× and book B at 1.0×

#### Scenario: Changing the global default
- **GIVEN** book B has no own speed
- **WHEN** the user sets the global default to 1.25×
- **THEN** book B plays at 1.25×

### Requirement: Volume boost
The system SHALL offer, on Android, a volume boost setting that raises output above the normal maximum for quiet recordings and applies to all books until changed. iOS has no boost; the setting is not shown there.

#### Scenario: Enable boost
- **GIVEN** boost is off
- **WHEN** the user turns boost on
- **THEN** output gain increases for the current and later books

#### Scenario: No boost on iOS
- **GIVEN** the app runs on iOS
- **WHEN** the playback settings are opened
- **THEN** no volume boost setting is shown

#### Scenario: Boost persists
- **GIVEN** boost is on
- **WHEN** the app is restarted and a book is played
- **THEN** boost is still on

### Requirement: Smart rewind
The system SHALL, when the user resumes after a pause, rewind by an amount that grows with the length of the pause, and SHALL let the user disable it or configure it. The default amounts are 0 s for pauses under 10 s, 5 s under 1 minute, 10 s under 10 minutes, 15 s under 1 hour and 30 s beyond.

#### Scenario: Short pause no rewind
- **GIVEN** playback was paused for 5 seconds at 10:00
- **WHEN** the user resumes
- **THEN** playback continues at 10:00

#### Scenario: Long pause rewinds more
- **GIVEN** playback was paused for 2 hours at 10:00
- **WHEN** the user resumes
- **THEN** playback restarts at 9:30

#### Scenario: Smart rewind disabled
- **GIVEN** smart rewind is turned off
- **WHEN** the user resumes after a 2 hour pause
- **THEN** playback continues at the paused position

#### Scenario: Rewind never goes before zero
- **GIVEN** a pause of 2 hours at position 0:10
- **WHEN** the user resumes
- **THEN** playback starts at 0:00

### Requirement: Queue and auto-play next
The system SHALL maintain a play queue and, when a book ends and auto-play is on, SHALL start the next queued book or else the next book in the same folder in the folder's display order. Users SHALL be able to add a book to the queue, reorder and clear it. The queue SHALL be kept across app restarts on the device, with entries for books that no longer exist dropped, and SHALL NOT be part of backups.

#### Scenario: Next book in the folder
- **GIVEN** a folder with books 1 to 3, auto-play on and book 1 reaching its end
- **WHEN** book 1 finishes
- **THEN** book 2 starts from its saved position

#### Scenario: Queue takes precedence
- **GIVEN** book X is queued and a next book exists in the folder
- **WHEN** the current book finishes
- **THEN** book X starts

#### Scenario: Folder display order
- **GIVEN** a folder displayed in manual order as books C, A, B and book C finishing
- **WHEN** auto-play is on
- **THEN** book A starts next

#### Scenario: Auto-play off
- **GIVEN** auto-play is off
- **WHEN** a book finishes
- **THEN** playback stops and no other book starts

#### Scenario: Last book in the folder
- **GIVEN** the finished book is the last in its folder and the queue is empty
- **WHEN** it finishes
- **THEN** playback stops

#### Scenario: Queue kept across a restart
- **GIVEN** books "A", "B" and "C" are queued in that order and "B" is moved to the front
- **WHEN** the app is restarted
- **THEN** the queue holds "B", "A" and "C" in that order

#### Scenario: Deleted book dropped from the restored queue
- **GIVEN** books "A", "B" and "C" are queued and book "B" is deleted from the library
- **WHEN** the app is restarted
- **THEN** the queue holds "A" and "C" in that order

### Requirement: End of book
The system SHALL, when playback reaches the end of the last chapter, stop, mark the book finished, and keep the position at the end until the user restarts or seeks.

#### Scenario: Book completes
- **GIVEN** playback within the last chapter
- **WHEN** the end is reached with no next book
- **THEN** playback stops and the book is marked finished

#### Scenario: Replay a finished book
- **GIVEN** a finished book
- **WHEN** the user taps play
- **THEN** playback starts from 0:00 and the book is no longer marked finished

### Requirement: Position persistence
The system SHALL save the listening position at least every 5 seconds while playing, and immediately on pause, seek, chapter change, book change, interruption and when the app moves to the background.

#### Scenario: Periodic save
- **GIVEN** a book is playing
- **WHEN** 5 seconds of audio pass
- **THEN** the stored position is within 5 seconds of the current position

#### Scenario: Save on pause
- **GIVEN** a book is playing
- **WHEN** the user pauses
- **THEN** the stored position equals the paused position

#### Scenario: Crash loses at most 5 seconds
- **GIVEN** playback is running
- **WHEN** the process is killed
- **THEN** the next start resumes at most 5 seconds before the kill position

### Requirement: Missing and corrupt files
The system SHALL detect a missing, unreadable or undecodable audio file, SHALL stop playback without crashing, and SHALL show an error naming the book and file with actions to retry or skip to the next file when one exists.

#### Scenario: Missing file at start
- **GIVEN** a book whose first file was deleted
- **WHEN** the user taps play
- **THEN** an error naming the file appears and nothing plays

#### Scenario: Corrupt file in the middle
- **GIVEN** playback reaches a corrupt second file of three
- **WHEN** decoding fails
- **THEN** playback pauses with an error and offers to skip to file three

#### Scenario: Retry after restoring the file
- **GIVEN** the missing-file error is shown
- **WHEN** the file is restored and the user taps retry
- **THEN** playback starts

### Requirement: Play while downloading
The system SHALL allow playing a book that is still downloading once its first chapter file is complete, SHALL play only completed files, and SHALL pause with a waiting state when playback reaches a file that is not yet complete, resuming automatically when it completes.

#### Scenario: Start after first file completes
- **GIVEN** a downloading book whose first file is complete
- **WHEN** the user taps play
- **THEN** playback starts

#### Scenario: Play before first file completes
- **GIVEN** a downloading book with no complete file
- **WHEN** the user taps play
- **THEN** play is unavailable and the book shows that it is downloading

#### Scenario: Catch up with the download
- **GIVEN** playback reaches the end of the last complete file while the download continues
- **WHEN** the next file is still incomplete
- **THEN** the player shows a waiting state and resumes automatically when the file completes

#### Scenario: Offline while waiting
- **GIVEN** the player is waiting for a file and the device is offline
- **WHEN** 30 seconds pass without progress
- **THEN** the player shows that the download is stalled and offers to keep waiting or stop
