@playback-background @domain
Feature: Restore after process death
  The last book, position and speed are restored after the process is killed; a
  sleep timer is not. On Android the media controls resume playback without opening
  the app.

  Scenario: Resume from the notification after kill
    Given Android and the process was killed while paused at 10:00
    When the user presses play on a headset or the notification
    Then the last book plays from 10:00

  Scenario: Sleep timer is not restored
    Given a sleep timer was running when the process was killed
    When the app restores state
    Then no sleep timer is active

  Scenario: Paused book stays in the Android media controls after the process ends
    Given Android and the book was paused at 10:00, in the app or from the notification
    When the app process ends
    Then the system media controls still offer the book at 10:00, and their play button resumes it without opening the app

  Scenario: No Android media controls for a finished or deleted book
    Given Android and the last played book was finished or deleted
    When the system asks which media to offer after the process ended
    Then Golpo offers no book
