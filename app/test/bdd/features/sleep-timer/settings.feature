# Generated copy of features/sleep-timer/settings.feature - do not edit; run tools/bdd/sync-features.sh
@sleep-timer @widget
Feature: Sleep timer settings
  Settings offers the fade-out switch, the shake-to-extend switch and the
  auto-activate window with its duration, kept across restarts.

  @wip
  Scenario: Change the window
    When the user sets the auto-activate window to 21:00 to 05:00 with 45 minutes
    And the app restarts
    Then the values are shown after a restart

  @wip
  Scenario: Settings are accessible
    Given a screen reader is on
    When the fade-out switch is focused
    Then it reads "Fade out, on"
    And the target is at least 44 points
