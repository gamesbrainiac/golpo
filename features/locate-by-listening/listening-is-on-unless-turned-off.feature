@locate-by-listening @domain
Feature: Listening is on unless turned off
  What is stored of the switch, and what switching off does.

  Scenario: An earlier choice is kept
    Given an installation from before Golpo asked, where the switch is on
    When Golpo reads the switch after the update
    Then it is on, and a listener who never touched it counts as not asked

  Scenario: Switching off stops a recognition
    Given a recognition is running
    When the listener switches the feature off
    Then the recognition is cancelled and no place is stored

  Scenario: Restored backup asks again
    Given a backup made while the switch was on
    When it is restored on another device
    Then the listener counts as not asked there
