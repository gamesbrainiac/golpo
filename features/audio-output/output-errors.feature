@audio-output @domain
Feature: Output errors
  Output failures are reported in plain words with a way forward and never lose the
  position.

  Scenario: Device unavailable
    Given the user picks a speaker that has just gone offline
    When the connection is attempted
    Then "Kitchen is not available" is shown and playback stays on the current output

  Scenario: Connection failed
    Given a Cast session cannot be established
    When the attempt times out after 15 seconds
    Then an error with Retry is shown and playback continues where it was

  Scenario: Receiver busy
    Given "Kitchen" is playing for another app
    When the user picks it
    Then a message says it is in use and the user can take over or cancel

  Scenario: Retry
    Given a Cast session could not be established
    When the user chooses Retry and the speaker answers
    Then the book moves to "Kitchen" at the position it had reached

  Scenario: Take over
    Given "Kitchen" is playing for another app and the user was told so
    When the user chooses Take over
    Then the book plays on "Kitchen" from the same position

  Scenario: Paused stays paused
    Given a book is paused at 20:00 and "Kitchen" cannot be connected
    When the user picks it
    Then the phone stays paused at 20:00 and nothing sounds anywhere
