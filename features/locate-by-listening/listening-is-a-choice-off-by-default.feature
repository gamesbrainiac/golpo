@locate-by-listening @domain
Feature: Listening is a choice, off by default
  Nobody is listened for before the listener has asked for it.

  @wip @LOC-503
  Scenario: Switching off stops a recognition
    Given a recognition is running
    When the listener switches the feature off
    Then the recognition is cancelled and no place is stored

  @wip @LOC-601
  Scenario: Restored backup leaves the switch off
    Given a backup made while the switch was on
    When it is restored on another device
    Then the switch is off there
