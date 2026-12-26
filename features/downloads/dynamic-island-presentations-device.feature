@downloads @domain
Feature: Dynamic Island presentations device
  The compact, minimal and expanded presentations are checked on iPhones with and without a Dynamic Island.

  # SRD-331 built the presentations and their rules (make test-ios-rules); the scenarios
  # stay owner-run: check 23 of docs/downloads-device-checklist.md.

  @owner-run
  Scenario: Compact presentation
    Given a download at 64 percent and no other live activity
    When the user leaves the app
    Then the island shows the Golpo mark on the leading side
    And a progress ring with "64%" on the trailing side

  @owner-run
  Scenario: Minimal presentation
    Given another app also has a live activity
    When both are active
    Then Golpo's activity shows only the progress ring

  @owner-run
  Scenario: Expanded presentation with actions
    Given iOS 17 or later
    When the user touches and holds the island
    Then the title, queued count, progress bar, bytes, time left, Pause and Cancel are shown
    And tapping Pause pauses the download without opening the app

  @owner-run
  Scenario: Cancel from the island
    Given iOS 17 or later
    When the user taps Cancel in the expanded island
    Then the app opens its cancel confirmation
    And nothing is cancelled before the user confirms

  @owner-run
  Scenario: Expanded presentation without actions
    Given iOS "16.1" to "16.6"
    When the user touches and holds the island
    Then the same information is shown with no buttons
    And tapping it opens the Downloads tab

  @owner-run
  Scenario: Download finishes
    Given a download is shown in the activity
    When the download finishes while the activity is shown
    Then the island briefly expands with the title, "ready to play" and a Play action on iOS 17 or later

  @owner-run
  Scenario: Screen reader
    Given a screen reader is on
    When a screen reader user focuses the island
    Then it announces the title, percent complete and the available actions

  @owner-run
  Scenario: Device without a Dynamic Island
    Given an iPhone without a Dynamic Island
    When a download runs
    Then only the lock screen presentation is used
