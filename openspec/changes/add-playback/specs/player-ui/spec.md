# Spec Delta

## Purpose

Defines the full-screen player and the mini player: what is shown, how it behaves with touch and assistive technology, and how it adapts to orientation, screen size and text scale.

## ADDED Requirements

### Requirement: Full-screen player layout
The system SHALL provide a full-screen player showing cover art, title, author, a chapter button, a scrubber with elapsed time, time remaining in the chapter and "left in book", previous chapter, skip back, play/pause, skip forward, next chapter, and a row of four controls: speed, sleep timer, bookmarks and output. The output control SHALL show an icon for the current output kind and open the "Play on" picker defined by the `audio-output` capability. While the Text tab shows in portrait, the same controls stand on a compact panel over the text instead (`text-reader`, "Player controls over the text").

#### Scenario: Open the player
- **GIVEN** a book is loaded
- **WHEN** the user opens the full-screen player
- **THEN** all listed elements are visible with the current book data

#### Scenario: Skip labels reflect settings
- **GIVEN** skip back is 15 seconds and skip forward is 30 seconds
- **WHEN** the player is shown
- **THEN** the skip buttons show 15 and 30

#### Scenario: Output control shows an icon
- **GIVEN** audio plays on the phone speaker
- **WHEN** the player is shown
- **THEN** the output control shows the phone icon and not the word "Phone" alone

#### Scenario: Cover missing
- **GIVEN** a book without a cover
- **WHEN** the player is shown
- **THEN** a placeholder cover with the book title initial is drawn

### Requirement: Scrubber
The scrubber SHALL show chapter elapsed time on the left, chapter remaining time on the right and book remaining time beneath (on the panel over the text the book remaining time is spoken only), SHALL preview the target time while dragging, and SHALL seek only when the drag ends.

#### Scenario: Drag preview
- **GIVEN** a book is playing
- **WHEN** the user drags the scrubber
- **THEN** the times show the drag target and playback seeks on release

#### Scenario: Position updates while playing
- **GIVEN** the user is not dragging
- **WHEN** audio advances
- **THEN** the scrubber and times update at least once per second

#### Scenario: Remaining time uses speed
- **GIVEN** speed is 1.5×
- **WHEN** the remaining times are shown
- **THEN** they are divided by 1.5

### Requirement: Chapter list
The chapter button SHALL open a list of chapters with title, start time and duration, SHALL highlight the current chapter, and SHALL jump to a chapter when it is tapped.

#### Scenario: Open the chapter list
- **GIVEN** a book with 12 chapters
- **WHEN** the user taps the chapter button
- **THEN** a list of 12 chapters opens with the current one highlighted and scrolled into view

#### Scenario: Jump to a chapter
- **GIVEN** the chapter list is open
- **WHEN** the user taps chapter 7
- **THEN** playback starts at chapter 7 and the list closes

### Requirement: Speed control
The speed control SHALL show the current speed, open a picker with a 0.05 step slider and quick presets, and SHALL offer applying the speed to this book or setting it as the global default.

#### Scenario: Change speed from the picker
- **WHEN** the user picks 1.75×
- **THEN** playback speed changes and the control shows 1.75×

#### Scenario: Save as default
- **GIVEN** the speed picker is open
- **WHEN** the user chooses "Use for all books"
- **THEN** the global default becomes the chosen speed

### Requirement: Mini player
The system SHALL show a mini player above the tab bar, or in landscape at the bottom of the content area beside the navigation rail, whenever a book is loaded, with cover, title, chapter, a progress line and play/pause, and SHALL open the full-screen player when tapped or swiped up.

The cover SHALL be 64 points in a window at least 600 points on its shortest side and 54 points on a phone, the filled play/pause button 60 and 54 points, and the progress line 4 points. At 200% text and 360 points width nothing SHALL be clipped and the library above it SHALL stay usable.

The mini player SHALL be of the same glass as the player controls over the text (text-reader, "Player controls over the text"). On every tab that shows it the page SHALL go on under it, and every list SHALL scroll clear of it, also at 200% text, in a short window and with the keyboard open. An item that takes the keyboard's or a screen reader's focus SHALL be brought above it.

#### Scenario: Mini player appears
- **GIVEN** no book is loaded
- **WHEN** the user starts a book
- **THEN** the mini player appears on every tab

#### Scenario: Mini player in landscape
- **GIVEN** a phone in landscape with a book loaded
- **WHEN** the Library tab is shown
- **THEN** the mini player sits at the bottom of the content beside the rail and does not cover the rail

#### Scenario: The library goes on under the mini player
- **GIVEN** a library longer than the screen with a book loaded
- **WHEN** the user scrolls the library to its end
- **THEN** tiles went on under the mini player on the way and the last one ends above it

#### Scenario: Open from the mini player
- **GIVEN** the mini player is visible
- **WHEN** the user taps it
- **THEN** the full-screen player opens

#### Scenario: Toggle from the mini player
- **GIVEN** the mini player is visible and playing
- **WHEN** the user taps its play/pause button
- **THEN** playback pauses and the full-screen player does not open

#### Scenario: Mini player with large text on a narrow phone
- **GIVEN** a phone 360 points wide at 200% text with a book loaded
- **WHEN** the Library tab is shown
- **THEN** the cover is 54 points, the play/pause button 54 points, every control is inside the window, and a library tile can be tapped above it

### Requirement: Dismissal and state
The full-screen player SHALL close by swiping down or tapping a close control, and playback SHALL continue unaffected. Opening a book from the library SHALL show the player in the paused or playing state matching the engine.

#### Scenario: Swipe down
- **GIVEN** the full-screen player is open and playing
- **WHEN** the user swipes down
- **THEN** the player closes and audio continues

#### Scenario: Error state in the player
- **GIVEN** a file error occurs
- **WHEN** the player is open
- **THEN** an inline error with retry and skip actions replaces the play button state

### Requirement: Accessibility labels and targets
Every control SHALL have a screen reader label and role, such as "Skip back 15 seconds" and "Play", SHALL have a touch target of at least 44 by 44 points, and SHALL announce state changes such as play and pause.

#### Scenario: Labels on the main controls
- **GIVEN** a screen reader is on
- **WHEN** focus moves over the transport controls
- **THEN** each is read with its action and interval

#### Scenario: Target size
- **WHEN** the layout is measured
- **THEN** every interactive control is at least 44 by 44 points

#### Scenario: Play state is announced
- **GIVEN** a screen reader is on
- **WHEN** the user activates play
- **THEN** the control label changes to "Pause"

### Requirement: Accessible scrubber
The scrubber SHALL be an adjustable element for assistive technology: it SHALL read "Position, 12 minutes 3 seconds of 40 minutes" and SHALL change by the skip interval on increment and decrement gestures.

#### Scenario: Read the value
- **GIVEN** a screen reader is on
- **WHEN** the scrubber is focused
- **THEN** it speaks the elapsed and total chapter time

#### Scenario: Adjust by swipe
- **GIVEN** the scrubber is focused and the forward interval is 30 seconds
- **WHEN** the user swipes up
- **THEN** the position moves 30 seconds forward

### Requirement: Text scaling and small screens
The player SHALL remain usable at 200 percent text size and on screens 320 points wide, by scaling or scrolling the content rather than clipping or overlapping controls, and SHALL keep the transport controls visible without scrolling.

#### Scenario: Large text
- **GIVEN** the system text size is 200 percent
- **WHEN** the player is opened
- **THEN** no text is clipped and the transport controls remain reachable

#### Scenario: Small screen
- **GIVEN** a 320 by 568 point screen
- **WHEN** the player is opened
- **THEN** cover art shrinks so that all controls fit

### Requirement: Landscape layout
In landscape the player SHALL place the cover on the left and the controls on the right and SHALL keep every control available. With the text tab shown the controls lie over the text instead (see text-reader, "Landscape and tablet layout").

#### Scenario: Rotate to landscape
- **GIVEN** the full-screen player is open in portrait
- **WHEN** the device is rotated to landscape
- **THEN** the cover sits on the left, the controls on the right and playback is not interrupted

### Requirement: Theming and offline state
The player SHALL use the ink and amber theme tokens in both dark and light variants, and SHALL work without network access for books stored on the device.

#### Scenario: Light theme
- **GIVEN** the light theme is active
- **WHEN** the player is opened
- **THEN** text and controls meet a contrast ratio of at least 4.5 to 1

#### Scenario: Airplane mode
- **GIVEN** the device is offline
- **WHEN** a stored book is played
- **THEN** playback and all player controls work

### Requirement: Sheets and pickers in landscape
The chapter list, speed picker, sleep timer sheet and bookmark sheet SHALL fit landscape height as scrolling panels or sheets, keep their primary action visible, and keep playback and the transport controls available.

#### Scenario: Sleep timer sheet in landscape
- **GIVEN** a phone in landscape at 200% text scale
- **WHEN** the sleep timer sheet opens
- **THEN** the presets scroll and the cancel control stays visible

#### Scenario: Rotate with a sheet open
- **GIVEN** the bookmark sheet is open in portrait
- **WHEN** the phone rotates to landscape
- **THEN** the sheet stays open and playback is not interrupted

### Requirement: Playback settings
The system SHALL provide a playback settings screen with the skip back and forward intervals, smart rewind (on and step table), auto-play next, mixing with other audio and, on Android, volume boost, each labelled with 44 point targets and kept across restarts.

#### Scenario: Change the forward interval
- **WHEN** the user sets skip forward to 45 seconds and restarts the app
- **THEN** the setting shows 45 and the player's forward button shows 45

#### Scenario: Settings are accessible
- **GIVEN** a screen reader is on
- **WHEN** the auto-play switch is focused
- **THEN** it reads "Auto-play next book, on"

### Requirement: Queue management
The system SHALL let the user add a book to the queue from a library row action and the player, and view, reorder and clear the queue, with non-drag reorder actions for screen readers.

#### Scenario: Add to queue
- **WHEN** the user chooses "Add to queue" on a library row
- **THEN** the book appears at the end of the queue

#### Scenario: Reorder without drag
- **GIVEN** a screen reader is on and the queue holds three books
- **WHEN** the user opens the item actions
- **THEN** "Move up" and "Move down" are available

#### Scenario: Clear the queue
- **WHEN** the user taps clear and confirms
- **THEN** the queue is empty

### Requirement: Open the player from the library
The system SHALL start or open playback when the library asks to open or resume a book, and SHALL stop and unload the book when the library asks to unload it.

#### Scenario: Tap a book in the library
- **WHEN** the user taps a book row
- **THEN** the book loads at its saved position, the mini player appears and the full-screen player opens

#### Scenario: Resume from the highlighted tile
- **WHEN** the user taps the highlighted tile of the library
- **THEN** playback starts from the saved position

#### Scenario: Book deleted while loaded
- **GIVEN** a book is playing
- **WHEN** the library deletes it
- **THEN** playback stops and the mini player is hidden
