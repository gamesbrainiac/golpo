# Spec Delta

## Purpose

Defines the sleep timer that stops playback after a chosen time or at the end of a chapter, with a gentle fade-out and easy extension.

## ADDED Requirements

### Requirement: Timer presets and custom duration
The system SHALL offer sleep timer presets of 5, 10, 15, 30, 45 and 60 minutes and a custom duration of 1 to 720 minutes, and SHALL start counting down when a duration is chosen.

#### Scenario: Choose a preset
- **WHEN** the user picks 30 minutes
- **THEN** a 30 minute countdown starts

#### Scenario: Custom duration
- **WHEN** the user enters 95 minutes
- **THEN** a 95 minute countdown starts

#### Scenario: Invalid custom duration
- **WHEN** the user enters 0 or more than 720 minutes
- **THEN** the value is rejected with a message and no timer starts

### Requirement: End of chapter
The system SHALL offer an "End of chapter" option that stops playback exactly when the current chapter ends.

#### Scenario: Stop at chapter end
- **GIVEN** end of chapter is selected and 4 minutes remain in the chapter
- **WHEN** the chapter ends
- **THEN** playback stops and the next chapter does not start

#### Scenario: Speed change keeps the target
- **GIVEN** end of chapter is selected
- **WHEN** the user changes speed
- **THEN** playback still stops at the chapter end

### Requirement: Countdown display
The system SHALL show the time left on the timer in the player and the sleep timer control while it is active, SHALL announce it for screen readers, and SHALL count real (wall-clock) time while audio is playing, not audio time.

#### Scenario: Countdown shown
- **GIVEN** a 15 minute timer is running
- **WHEN** the player is visible
- **THEN** the remaining time is shown and updates each second

#### Scenario: Pausing pauses the timer
- **GIVEN** a timer with 10 minutes left
- **WHEN** the user pauses for 5 minutes and resumes
- **THEN** 10 minutes remain

#### Scenario: Real time at higher speed
- **GIVEN** a 30 minute timer and speed 2.0x
- **WHEN** 30 minutes of real time pass while playing
- **THEN** the timer fires

#### Scenario: Accessible state
- **GIVEN** a screen reader is on
- **WHEN** the sleep timer control is focused
- **THEN** it reads "Sleep timer, 10 minutes left"

### Requirement: Fade-out
The system SHALL fade the volume to silence over the last 30 seconds of the timer, then pause playback and restore the volume setting, and the fade SHALL be disable-able in settings.

#### Scenario: Fade then pause
- **GIVEN** a timer with 30 seconds left
- **WHEN** the timer ends
- **THEN** volume ramps to silence, playback pauses, and the next play uses normal volume

#### Scenario: Fade disabled
- **GIVEN** fade-out is off
- **WHEN** the timer ends
- **THEN** playback pauses at once

### Requirement: Extend by shake or tap
The system SHALL let the user extend an active timer by shaking the phone or tapping an extend action, during the last minute and for 30 seconds after it fires, adding the last chosen duration, and a shake after expiry SHALL resume playback.

#### Scenario: Shake in the last minute
- **GIVEN** a 15 minute timer with 40 seconds left and shake-to-extend on
- **WHEN** the user shakes the phone
- **THEN** the timer is extended by 15 minutes and the fade is cancelled

#### Scenario: Shake after expiry
- **GIVEN** the timer fired 10 seconds ago
- **WHEN** the user shakes the phone
- **THEN** playback resumes and a new timer starts

#### Scenario: Shake after expiry on iOS
- **GIVEN** iOS and the timer fired while the app is in the background
- **WHEN** the user shakes the phone
- **THEN** playback resumes only if the app is still running, otherwise the notification or the app is used

#### Scenario: Shake disabled
- **GIVEN** shake-to-extend is off
- **WHEN** the user shakes the phone
- **THEN** nothing changes

### Requirement: Auto-activate window
The system SHALL offer an option to start a sleep timer automatically when playback starts within a user-set time window, such as 22:00 to 06:00.

#### Scenario: Start inside the window
- **GIVEN** auto-activate is on with a 22:00 to 06:00 window and a 30 minute duration
- **WHEN** the user starts playback at 23:15
- **THEN** a 30 minute timer starts

#### Scenario: Start outside the window
- **GIVEN** the same setting
- **WHEN** the user starts playback at 14:00
- **THEN** no timer starts

### Requirement: Cancel and background behaviour
The system SHALL let the user cancel the timer at any time, SHALL keep it running and able to stop playback while the app is in the background or the screen is locked, and SHALL clear it after process death.

#### Scenario: Cancel
- **GIVEN** a timer is running
- **WHEN** the user taps cancel
- **THEN** the countdown disappears and playback continues indefinitely

#### Scenario: Locked screen
- **GIVEN** a 5 minute timer and a locked screen
- **WHEN** 5 minutes of playback pass
- **THEN** playback fades and pauses

#### Scenario: Process killed
- **GIVEN** a timer is running
- **WHEN** the process is killed and the app restarts
- **THEN** no timer is active

### Requirement: Sleep timer notifications
On Android the system SHALL show a countdown notification during the last 5 minutes of an active timer with the actions "Add 10 min" and "Turn off". On iOS it SHALL post a notification when the timer has paused playback. Neither SHALL be shown while this notification type is turned off.

#### Scenario: Android countdown appears
- **GIVEN** Android, a running timer and the sleep timer notification type on
- **WHEN** 5 minutes remain
- **THEN** a countdown notification shows the time left with "Add 10 min" and "Turn off"

#### Scenario: Add 10 min from the background
- **GIVEN** the countdown notification is shown and the app is in the background
- **WHEN** the user taps "Add 10 min"
- **THEN** the timer gains 10 minutes, any fade is cancelled and the countdown updates

#### Scenario: Turn off from the background
- **GIVEN** the countdown notification is shown and the screen is locked
- **WHEN** the user taps "Turn off"
- **THEN** the timer is cancelled, the notification goes away and playback continues

#### Scenario: Notification ends with the timer
- **GIVEN** the countdown notification is shown
- **WHEN** the timer fires
- **THEN** the countdown notification is removed

#### Scenario: iOS notified after the pause
- **GIVEN** iOS and the sleep timer notification type on
- **WHEN** the timer pauses playback while the app is in the background
- **THEN** a notification "Sleep timer paused Dracula" is posted

#### Scenario: Tapping the iOS notification
- **GIVEN** the iOS notification is shown
- **WHEN** the user taps it
- **THEN** the player opens paused at the stopped position

#### Scenario: Type turned off
- **GIVEN** the sleep timer notification type is off
- **WHEN** a timer enters its final minutes and later fires
- **THEN** no notification is shown on either platform and the timer still works

#### Scenario: Actions are accessible
- **GIVEN** a screen reader is on
- **WHEN** the countdown notification is inspected
- **THEN** it reads "Sleep timer, 4 minutes left" and the actions "Add 10 minutes" and "Turn off sleep timer"

### Requirement: Sleep timer notification setting
The system SHALL own the "Sleep timer" notification type: one on and off switch in Settings, one Android channel "Sleep timer" for the type, and on iOS the permission request made the first time a timer is started, not at launch. Notification permission itself is described in playback-background.

#### Scenario: Switch in settings
- **WHEN** the user opens notification settings
- **THEN** a "Sleep timer" switch is shown, on by default

#### Scenario: Android channel
- **GIVEN** Android 8 or later
- **WHEN** the first sleep timer notification is shown
- **THEN** it uses the "Sleep timer" channel and system channel settings can silence it

#### Scenario: iOS asks at first timer
- **GIVEN** iOS and permission never requested
- **WHEN** the user starts a sleep timer for the first time
- **THEN** the permission prompt is shown once and not at app launch

#### Scenario: Permission denied
- **GIVEN** notification permission is denied
- **WHEN** a timer runs
- **THEN** the timer works and no notification is shown

#### Scenario: Switch is accessible
- **GIVEN** a screen reader is on
- **WHEN** the switch is focused
- **THEN** it reads "Sleep timer notifications, on" with a 44 pt target

### Requirement: Sleep timer settings
The system SHALL offer in Settings the fade-out switch, the shake-to-extend switch and the auto-activate window with its duration, each with labels and 44 pt targets, and SHALL keep them across restarts.

#### Scenario: Change the window
- **WHEN** the user sets the auto-activate window to 21:00 to 05:00 with 45 minutes
- **THEN** the values are shown after a restart

#### Scenario: Settings are accessible
- **GIVEN** a screen reader is on
- **WHEN** the fade-out switch is focused
- **THEN** it reads "Fade out, on" and has a target of at least 44 points
