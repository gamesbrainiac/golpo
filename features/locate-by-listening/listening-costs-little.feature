@locate-by-listening @domain
Feature: Listening costs little
  Golpo leaves out what is not needed and never makes the player wait.

  @wip @LOC-503
  Scenario: A point is already near
    Given a place was found at 12:00 of the chapter
    When the listener pauses at 12:40
    Then no recognition runs

  @wip @LOC-503
  Scenario: Low power mode
    Given the device is in low power mode
    When the listener pauses with the Text tab showing
    Then no recognition runs, and "Find my place" still works

  @wip @LOC-503
  Scenario: Hot device
    Given the device reports that it is hot
    When the listener pauses with the Text tab showing
    Then no recognition runs, and "Find my place" still works

  @wip @LOC-503
  Scenario: Recognition takes too long
    When a recognition has no result after 10 seconds
    Then it is cancelled, nothing changes and the controls worked all the time
