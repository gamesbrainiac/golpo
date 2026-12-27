@locate-by-listening @widget
Feature: A failure of listening can be explained
  Every cause has its own words, and Settings lists the last attempts.

  @wip @LOC-605
  Scenario: Unreadable audio is named
    When the audio of the place cannot be read
    Then the reason says that this audio file cannot be read, not that something did not work

  @wip @LOC-605
  Scenario: The last attempts
    Given a recognition failed with a technical cause
    When the listener opens the last attempts in Settings
    Then the attempt is listed with its time and cause, without any word that was heard and without the name of the book
