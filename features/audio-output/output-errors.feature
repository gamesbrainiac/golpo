@audio-output @domain
Feature: Output errors
  Output failures are reported in plain words with a way forward and never lose the
  position.

  @wip @PLY-714
  Scenario: Device unavailable
    Given the user picks a speaker that has just gone offline
    When the connection is attempted
    Then "Kitchen is not available" is shown and playback stays on the current output

  @wip @PLY-714
  Scenario: Connection failed
    Given a Cast session cannot be established
    When the attempt times out after 15 seconds
    Then an error with Retry is shown and playback continues where it was

  @wip @PLY-714
  Scenario: Receiver busy
    Given "Kitchen" is playing for another app
    When the user picks it
    Then a message says it is in use and the user can take over or cancel
