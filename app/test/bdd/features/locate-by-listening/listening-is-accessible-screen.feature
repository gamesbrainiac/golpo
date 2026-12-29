# Generated copy of features/locate-by-listening/listening-is-accessible-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Listening is accessible
  Every state by screen reader, by keyboard and in large text.

  Scenario: Screen reader hears the result
    Given a screen reader is on
    When a pause finds the place
    Then the result is announced once and the focus stays where it was

  Scenario: Large text on a small phone
    Given a width of 320 points and 200 percent text size
    When each state of the Text tab and the switch is shown
    Then every word can be read and every action can be reached
