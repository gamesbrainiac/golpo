# Generated copy of features/downloads/ios-download-live-activity.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: iOS download Live Activity
  The Live Activity ends with the queue and is skipped when disabled.

  @wip
  Scenario: Activity ends
    Given the Live Activity is shown
    When the queue empties
    Then the activity shows the last finished title for a few seconds, then ends
    And the finished notification is the only trace

  @wip
  Scenario: Live Activities disabled
    Given the user disabled Live Activities for Golpo
    When a download starts
    Then no Live Activity is requested
    And downloads run normally

  @wip
  Scenario: Suspended app
    Given the app is suspended during a multi-file download
    When a file completes and the system wakes the app
    Then the activity updates to the new progress
    And the activity does not change between file completions
