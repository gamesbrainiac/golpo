# Generated copy of features/downloads/preparing.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Preparing a download
  A source that needs time to prepare a download shows "Preparing download" and is asked again.

  @wip
  Scenario: Provider ready after two waits
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" fails twice with "rate-limited" and retryAfterSeconds 30 and then returns a descriptor
    When the user taps "Download" on the book screen
    Then the book screen shows "Preparing download" for about a minute
    And the book screen then shows "Added to downloads"

  @wip
  Scenario: Cancel while preparing
    Given the "LibriVox" book screen is open
    And the book screen shows "Preparing download"
    When the user taps "Cancel" on the book screen
    Then no further getDownload call is made
    And the book screen offers "Download" again

  @wip
  Scenario: Preparing takes too long
    Given the "LibriVox" book screen is open
    And getDownload of "LibriVox" keeps failing with "rate-limited" for 30 minutes
    When the user taps "Download" on the book screen
    Then the book screen shows "This is taking longer than usual"
    And the book screen offers "Try again" and "Plugin settings"

  @wip
  Scenario: Preparing is announced
    Given a screen reader is on
    And the "LibriVox" book screen is open
    When the book screen enters "Preparing download"
    Then a polite announcement reads "Preparing download"
    And the announcement is made once
    And the "Cancel" button tap target is at least 44 points
