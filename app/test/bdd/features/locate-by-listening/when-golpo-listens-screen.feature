# Generated copy of features/locate-by-listening/when-golpo-listens-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: When Golpo listens
  Play, a pause and the opened Text tab, and one recognition at a time.

  Scenario: Pause with the text showing
    Given the switch is on and the Text tab is showing
    When the listener pauses and stays paused for one second
    Then one recognition runs for the current position

  Scenario: Play with the text showing
    Given the book is paused at a place that was not found, and the Text tab is showing
    When the listener plays and it plays for one second
    Then one recognition runs for the current position

  Scenario: Pause under the cover
    Given the switch is on and Cover is showing
    When the listener pauses
    Then no recognition runs

  Scenario: Text tab is opened
    Given the switch is on
    When the listener changes from Cover to Text
    Then one recognition runs for the current position and playback goes on as before
