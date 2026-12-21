# Generated copy of features/downloads/storage-summary-and-deleting-downloads.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Storage summary and deleting downloads
  The footer summarises storage; partial entries free their data when deleted.

  @wip
  Scenario: Summary figures
    Given two partial downloads use 500 MB and downloaded books use 4 GB with 12 GB free
    When the Downloads tab is displayed
    Then the footer shows "500 MB in progress, 4 GB downloaded, 12 GB free"

  @wip
  Scenario: Delete frees space
    Given a partial entry of 500 MB
    When the user deletes the partial entry
    Then the in-progress figure drops by 500 MB

  @wip
  Scenario: Finished audio is managed in the library
    Given the Downloads tab footer is shown
    When the user taps "Manage downloaded books"
    Then the library storage view opens

  @wip
  Scenario: Summary is readable
    Given a screen reader is on
    And the Downloads tab footer is shown
    When a screen reader reads the footer
    Then it reads one sentence with units spelled out
