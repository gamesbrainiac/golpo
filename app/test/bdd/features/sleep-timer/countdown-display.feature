# Generated copy of features/sleep-timer/countdown-display.feature - do not edit; run tools/bdd/sync-features.sh
@sleep-timer @widget
Feature: Countdown display
  The time left on the timer is shown in the player and on the sleep timer control
  while it is active, and announced for screen readers.

  @wip
  Scenario: Countdown shown
    Given a 15 minute timer is running
    When the player is visible
    Then the remaining time is shown and updates each second

  @wip
  Scenario: Accessible state
    Given a screen reader is on
    And a timer with 10 minutes left
    When the sleep timer control is focused
    Then it reads "Sleep timer, 10 minutes left"
