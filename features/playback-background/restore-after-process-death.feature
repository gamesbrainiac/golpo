@playback-background @domain
Feature: Restore after process death
  The last book, position and speed are restored after the process is killed; a
  sleep timer is not. On Android the media controls resume playback without opening
  the app.

  @wip @PLY-208
  Scenario: Resume from the notification after kill
    Given Android and the process was killed while paused at 10:00
    When the user presses play on a headset or the notification
    Then the last book plays from 10:00

  @wip @PLY-208
  Scenario: Sleep timer is not restored
    Given a sleep timer was running when the process was killed
    When the app restores state
    Then no sleep timer is active
