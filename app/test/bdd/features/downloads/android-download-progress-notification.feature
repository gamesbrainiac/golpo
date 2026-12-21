# Generated copy of features/downloads/android-download-progress-notification.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Android download progress notification
  One ongoing notification summarises the whole queue on Android.

  @wip
  Scenario: Summary content
    Given Android with "Dracula" at 42 percent, 210 MB of 500 MB, 12 minutes left and 2 queued
    When the notification is shown
    Then it shows "Dracula", "42%", "210 MB of 500 MB", "12 min left" and "2 queued"

  @wip
  Scenario: One notification for many files
    Given Android with a 12-file title and two queued titles
    When files complete one after another
    Then a single notification is updated
    And none is added

  @wip
  Scenario: Pause from the notification
    Given the progress notification is shown and the app is in the background
    When the user taps "Pause" on the notification
    Then all active transfers pause
    And the action becomes "Resume"

  @wip
  Scenario: Cancel from the notification asks first
    Given the progress notification is shown
    When the user taps "Cancel" on the notification
    Then the app opens a confirmation before anything is cancelled

  @wip
  Scenario: Queue empties
    Given the last title finishes
    When no entry remains active or queued
    Then the progress notification is removed
    And the service stops
