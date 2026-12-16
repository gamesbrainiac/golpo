# Spec Delta

## Purpose

Defines how Golpo keeps playing when the app is not in the foreground, cooperates with other audio and calls, exposes system media controls, and restores itself after the process is killed.

## ADDED Requirements

### Requirement: Background playback
The system SHALL continue playback when the app is backgrounded or the screen is locked, on both iOS and Android, until the user pauses or playback ends.

#### Scenario: Lock the screen while playing
- **GIVEN** a book is playing
- **WHEN** the user locks the device
- **THEN** audio continues without interruption

#### Scenario: Switch to another app
- **GIVEN** a book is playing
- **WHEN** the user opens another app that does not take audio focus
- **THEN** audio continues

#### Scenario: Android notification keeps the service alive
- **GIVEN** a book is playing on Android
- **WHEN** the app is swiped from recents
- **THEN** playback continues and the media notification remains

### Requirement: Audio focus and interruptions
The system SHALL pause when another app or a call takes audio focus, and SHALL resume automatically after a transient interruption ends when playback was active before it. It SHALL NOT resume after a permanent loss of focus.

#### Scenario: Phone call interrupts
- **GIVEN** a book is playing
- **WHEN** a call starts
- **THEN** playback pauses and the position is saved

#### Scenario: Resume after the call
- **GIVEN** playback was paused by a call and the call ends
- **WHEN** the system signals that resuming is allowed
- **THEN** playback resumes

#### Scenario: Another media app takes focus
- **GIVEN** a book is playing and another app starts music
- **WHEN** focus is lost permanently
- **THEN** playback pauses and does not resume by itself

#### Scenario: Short notification sound
- **GIVEN** a book is playing
- **WHEN** a notification sound requests transient ducking
- **THEN** the volume lowers briefly and then returns to normal

### Requirement: Becoming noisy
The system SHALL pause playback when headphones are unplugged or a Bluetooth output disconnects, and SHALL NOT resume automatically when they are reconnected.

#### Scenario: Unplug headphones
- **GIVEN** a book is playing through wired headphones
- **WHEN** the headphones are unplugged
- **THEN** playback pauses

#### Scenario: Bluetooth disconnects
- **GIVEN** a book is playing through a Bluetooth headset
- **WHEN** the headset disconnects
- **THEN** playback pauses instead of moving to the speaker

#### Scenario: Reconnect does not resume
- **GIVEN** playback was paused because headphones were unplugged
- **WHEN** they are plugged in again
- **THEN** playback stays paused

### Requirement: System media controls
The system SHALL publish the current book to the lock screen, notification shade and control centre with title, author, chapter title, cover art, position and duration, and SHALL handle play, pause, seek, and skip back and forward from them. Skip amounts SHALL follow the user's configured intervals, and tapping the control surface SHALL open the player.

#### Scenario: Metadata shown
- **GIVEN** a book with cover art is playing
- **WHEN** the lock screen is opened
- **THEN** it shows title, author, chapter, cover and a scrubber

#### Scenario: Skip from the lock screen
- **GIVEN** skip forward is set to 30 seconds
- **WHEN** the user taps skip forward on the lock screen
- **THEN** the position advances 30 seconds

#### Scenario: Skip follows a changed interval
- **GIVEN** the user changed skip back to 20 seconds in settings
- **WHEN** the user taps skip back on the media controls
- **THEN** the position moves back 20 seconds and the control label says 20

#### Scenario: Tap opens the player
- **GIVEN** the media notification or lock-screen card is shown
- **WHEN** the user taps its body
- **THEN** Golpo opens on the full-screen player for that book

#### Scenario: Book without a cover
- **GIVEN** a book with no cover
- **WHEN** the media controls are shown
- **THEN** a default Golpo artwork is used

#### Scenario: Controls follow chapter changes
- **GIVEN** playback crosses into the next chapter
- **WHEN** the chapter changes
- **THEN** the media controls update the chapter title and times

### Requirement: Android media notification
On Android the media notification SHALL show the book title, the line "Chapter N · Author", the cover, an icon for the current output kind (with the device name as its description) and a seek bar, with at most five actions in this order: previous chapter, rewind, play or pause, forward, next chapter. Add bookmark SHALL be in the overflow. Rewind and forward SHALL use the configured intervals (defaults 15 and 30).

#### Scenario: Content and actions
- **GIVEN** chapter 3 of a book by "Bram Stoker" plays on a Bluetooth device "Buds"
- **WHEN** the media notification is expanded
- **THEN** it shows the title, "Chapter 3 · Bram Stoker", the cover, the Bluetooth icon described as "Buds", a seek bar and the five actions

#### Scenario: Add bookmark from the notification
- **GIVEN** a book is playing at 12:30
- **WHEN** the user taps "Add bookmark" in the notification overflow
- **THEN** a bookmark is created at 12:30 and playback continues

#### Scenario: Chapter actions
- **GIVEN** playback is in chapter 3 of 10
- **WHEN** the user taps next chapter in the notification
- **THEN** playback moves to chapter 4 and the line reads "Chapter 4 · Author"

#### Scenario: First and last chapter
- **GIVEN** playback is in the last chapter
- **WHEN** the notification is shown
- **THEN** the next chapter action is disabled

#### Scenario: Route changes
- **GIVEN** the notification shows the Bluetooth icon for "Buds"
- **WHEN** audio moves to the phone speaker
- **THEN** the notification shows the phone icon

### Requirement: iOS lock screen and Control Centre controls
On iOS the lock screen and Control Centre card SHALL show the cover, title, the chapter and author, and a scrubber, with the actions rewind, play or pause and forward using the configured intervals (defaults 15 and 30), and no output icon. Chapter commands SHALL be enabled only while a Bluetooth or wired output is current, so that the card keeps the skip buttons on the phone speaker.

#### Scenario: Card content
- **GIVEN** a book is playing on iOS
- **WHEN** Control Centre is opened
- **THEN** it shows cover, title, chapter and author, a scrubber, rewind, play or pause and forward

#### Scenario: No output icon on the lock screen
- **GIVEN** a book plays on iOS through a Bluetooth device
- **WHEN** the lock screen card is shown
- **THEN** it has no output icon of its own

#### Scenario: Chapter commands on a headset
- **GIVEN** a Bluetooth headset is the current output on iOS
- **WHEN** the headset next button is pressed
- **THEN** playback moves to the next chapter

#### Scenario: Skip buttons on the speaker
- **GIVEN** the phone speaker is the current output on iOS
- **WHEN** the lock screen card is shown
- **THEN** it offers rewind and forward and the chapter commands are off

#### Scenario: Scrub from the lock screen
- **GIVEN** the lock screen card is shown
- **WHEN** the user drags the scrubber to 20:00
- **THEN** playback seeks to 20:00

#### Scenario: Paused card stays
- **GIVEN** the user pauses from the lock screen
- **WHEN** the screen stays locked
- **THEN** the card remains and play resumes playback

### Requirement: Headset and Bluetooth buttons
The system SHALL respond to headset and Bluetooth media buttons: play, pause, toggle, next and previous. Next and previous SHALL move chapters, and a double press of toggle SHALL act as next.

#### Scenario: Single press toggles
- **GIVEN** a book is playing and a headset is connected
- **WHEN** the user presses the headset button once
- **THEN** playback pauses

#### Scenario: Next track button
- **GIVEN** a Bluetooth remote with a next button
- **WHEN** the user presses next
- **THEN** playback moves to the next chapter

#### Scenario: Press with no book loaded
- **GIVEN** no book has ever played
- **WHEN** a play button is pressed on a headset
- **THEN** the most recently listened book starts, or nothing happens when there is none

### Requirement: Output route display
The system SHALL observe the current audio output (phone speaker, wired, Bluetooth, AirPlay, Cast) and its device name and publish it to the player and media controls as an icon for the output kind, never as text alone. Selecting another output is defined by the `audio-output` capability.

#### Scenario: Show the active route
- **GIVEN** audio is routed to a Bluetooth device named "Buds"
- **WHEN** the output control is displayed
- **THEN** it shows the Bluetooth icon with the accessible label "Output: Buds, Bluetooth"

#### Scenario: Route disappears
- **GIVEN** the chosen output disconnects
- **WHEN** the route changes
- **THEN** the control shows the icon of the new active route

### Requirement: Restore after process death
The system SHALL restore the last book, position and speed after the app process is killed. A sleep timer is not restored. On Android the media controls SHALL resume playback without opening the app; on iOS a killed app cannot receive remote commands and restores when opened.

#### Scenario: Resume from the notification after kill
- **GIVEN** Android and the process was killed while paused at 10:00
- **WHEN** the user presses play on a headset or the notification
- **THEN** the last book plays from 10:00

#### Scenario: Sleep timer is not restored
- **GIVEN** a sleep timer was running when the process was killed
- **WHEN** the app restores state
- **THEN** no sleep timer is active

#### Scenario: Reopen after kill
- **GIVEN** the process was killed
- **WHEN** the app is opened
- **THEN** the mini player shows the last book at its saved position, paused

#### Scenario: Last book was deleted
- **GIVEN** the last played book was deleted
- **WHEN** the app restores state
- **THEN** no book is loaded and the mini player is hidden

#### Scenario: Paused book stays in the Android media controls after the process ends
- **GIVEN** Android and the book was paused at 10:00, in the app or from the notification
- **WHEN** the app process ends
- **THEN** the system media controls still offer the book at 10:00, and their play button resumes it without opening the app

#### Scenario: No Android media controls for a finished or deleted book
- **GIVEN** Android and the last played book was finished or deleted
- **WHEN** the system asks which media to offer after the process ended
- **THEN** Golpo offers no book

### Requirement: Unsupported surfaces are deferred
The system SHALL NOT expose CarPlay, Android Auto, watch or widget surfaces in this change. The system media session SHALL keep them possible later without changes to the engine's public interface.

#### Scenario: No car integration
- **WHEN** the app is connected to a car head unit
- **THEN** it behaves as an ordinary Bluetooth audio source

### Requirement: Notification permission
The system SHALL request the notification permission on Android 13 and later the first time playback starts, and SHALL keep playing, with controls only on the lock screen, when it is denied.

#### Scenario: First play asks for permission
- **GIVEN** Android 13 and the permission was never requested
- **WHEN** the user starts playback for the first time
- **THEN** the permission prompt is shown once

#### Scenario: Permission denied
- **GIVEN** the user denied the notification permission
- **WHEN** a book plays in the background
- **THEN** audio continues and no further prompts appear during playback

#### Scenario: Lock-screen controls with permission denied
- **GIVEN** the notification permission is denied
- **WHEN** a book plays and the device is locked
- **THEN** the lock-screen controls still show and work for play, pause, seek and skip

#### Scenario: Denied on iOS
- **GIVEN** iOS and notification permission was never granted
- **WHEN** a book plays and the device is locked
- **THEN** the lock screen card works and no permission prompt is shown for it

### Requirement: Silent switch and mixing
The system SHALL play audiobook audio regardless of the iOS silent switch, and SHALL stop other apps' audio when playback starts unless the user has chosen to mix with others in settings.

#### Scenario: Silent switch on
- **GIVEN** the iOS ring/silent switch is on silent
- **WHEN** the user plays a book
- **THEN** audio is heard

#### Scenario: Mix with others
- **GIVEN** mixing with other audio is enabled and music is playing
- **WHEN** the user plays a book
- **THEN** both play and the book is not paused by the music app

### Requirement: Media control accessibility
The system SHALL keep custom controls in the Golpo notification labelled for screen readers (play, pause, skip back N seconds, skip forward N seconds, next chapter, previous chapter).

#### Scenario: Notification actions are labelled
- **GIVEN** a screen reader is on and the notification is shown
- **WHEN** the actions are inspected
- **THEN** each has a spoken label that includes the interval for skip actions

#### Scenario: Custom actions are labelled
- **GIVEN** a screen reader is on and the media notification is shown
- **WHEN** the add bookmark and chapter actions are inspected
- **THEN** they read "Add bookmark", "Previous chapter" and "Next chapter"

#### Scenario: Notification content is readable
- **GIVEN** a screen reader is on
- **WHEN** the media notification is focused
- **THEN** it reads the title, chapter, author and play state as one sentence
