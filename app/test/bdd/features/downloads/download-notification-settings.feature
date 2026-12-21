# Generated copy of features/downloads/download-notification-settings.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Download notification settings
  Three notification types each have a switch, an Android channel and their own rules.

  @wip
  Scenario: Three switches
    When the user opens notification settings
    Then switches for "Download progress", "Download finished" and "Needs attention" are shown
    And each switch is on by default

  @wip
  Scenario: One channel per type
    Given Android 8 or later
    When the first download starts
    Then the channels "Download progress", "Download finished" and "Needs attention" exist
    And "Download progress" has low importance
    And each type posts only to its own channel

  @wip
  Scenario: Progress type off
    Given the switch "Download progress" is off
    When a download runs in the background
    Then no progress notification or Live Activity is shown
    And finished and attention notifications still follow their switches

  @wip
  Scenario: Android foreground requirement
    Given Android and the switch "Download progress" is off
    When a download runs in the background
    Then the foreground service still keeps the transfer alive with a minimal system-required notification

  @wip
  Scenario: iOS asks at first download
    Given iOS and notification permission was never requested
    When the user starts the first download
    Then the permission prompt is shown once
    And no permission prompt was shown at launch

  @wip
  Scenario: Permission denied shows the settings link
    Given notification permission is denied
    When the Downloads tab opens
    Then the "Notifications are off" hint is shown with a link to system settings

  @wip
  Scenario: Notification actions are accessible
    Given a screen reader is on
    When a download notification and its actions are inspected
    Then the content reads as one sentence
    And the actions read "Pause Dracula", "Cancel Dracula", "Play Dracula" and "Sign in to continue Dracula"
