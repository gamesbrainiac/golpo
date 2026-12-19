# Generated copy of features/sleep-timer/notification-setting.feature - do not edit; run tools/bdd/sync-features.sh
@sleep-timer @widget
Feature: Sleep timer notification setting
  The "Sleep timer" notification type has one switch in Settings, one Android
  channel, and on iOS the permission request is made the first time a timer starts.

  @wip
  Scenario: Switch in settings
    When the user opens notification settings
    Then a "Sleep timer" switch is shown, on by default

  @wip
  Scenario: Android channel
    Given Android 8 or later
    When the first sleep timer notification is shown
    Then it uses the "Sleep timer" channel and system channel settings can silence it

  @wip
  Scenario: iOS asks at first timer
    Given iOS and permission never requested
    When the user starts a sleep timer for the first time
    Then the permission prompt is shown once and not at app launch

  @wip
  Scenario: Permission denied
    Given notification permission is denied
    When a timer runs
    Then the timer works and no notification is shown

  @wip
  Scenario: Switch is accessible
    Given a screen reader is on
    And the notification settings are open
    When the switch is focused
    Then it reads "Sleep timer notifications, on"
    And the target is at least 44 points
