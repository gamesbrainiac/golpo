# Generated copy of features/locate-by-listening/a-failure-of-listening-can-be-explained-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: A failure of listening can be explained
  What the listener reads, and what somebody who helps can read.

  Scenario: Unreadable audio is named
    When the audio of the place cannot be read
    Then the last attempts say that this audio file cannot be read, not that something did not work

  Scenario: The last attempts
    Given a recognition failed with a technical cause
    When the listener opens the last attempts in Settings
    Then the attempt is listed with its time and cause, without any word that was heard and without the name of the book
