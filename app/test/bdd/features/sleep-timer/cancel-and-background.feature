# Generated copy of features/sleep-timer/cancel-and-background.feature - do not edit; run tools/bdd/sync-features.sh
@sleep-timer @widget
Feature: Cancel and background behaviour
  The timer can be cancelled at any time, keeps running and stops playback while
  the app is in the background or the screen is locked, and is cleared after process
  death.

  @wip
  Scenario: Cancel
    Given a timer is running
    When the user taps cancel
    Then the countdown disappears and playback continues indefinitely

  @wip
  Scenario: Locked screen
    Given a 5 minute timer and a locked screen
    When 5 minutes of playback pass
    Then playback fades and pauses

  @wip
  Scenario: Process killed
    Given a timer is running
    When the process is killed and the app restarts
    Then no timer is active
