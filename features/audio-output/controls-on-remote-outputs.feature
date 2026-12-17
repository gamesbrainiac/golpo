@audio-output @domain
Feature: Controls on remote outputs
  Playback controls, bookmarks and position saving keep working on remote outputs, and
  the speed control shows what the receiver reports.

  @wip @PLY-709
  Scenario: Seek on Cast
    Given a book plays on "Kitchen"
    When the user drags the scrubber to 30:00
    Then "Kitchen" plays from 30:00

  @wip @PLY-709
  Scenario: Position saved remotely
    Given a book plays on "Kitchen" for 10 seconds
    When the phone process is killed
    Then the saved position is at most 5 seconds behind

  @wip @PLY-709
  Scenario: Speed within receiver support
    Given the receiver supports speed
    When the user picks 1.5×
    Then the receiver plays at 1.5×

  @wip @PLY-709
  Scenario: Speed fallback
    Given the receiver clamps or ignores speed
    When the user picks 3×
    Then the control shows the reported speed with the note "Limited by this device" and the chosen speed returns on the phone

  @wip @PLY-709
  Scenario: Bookmark and lock screen
    Given a book plays on "Kitchen"
    When the user adds a bookmark and pauses from the lock screen
    Then the bookmark is stored at the remote position and "Kitchen" pauses
