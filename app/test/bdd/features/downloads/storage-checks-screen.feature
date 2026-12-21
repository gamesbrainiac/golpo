# Generated copy of features/downloads/storage-checks-screen.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Storage checks screen
  The storage shortfall is read in plain words.

  @wip
  Scenario: Storage message is accessible
    Given a screen reader is on
    And the Downloads tab shows an entry that needs 1.2 GB more
    When a screen reader focuses the entry
    Then it reads the shortfall in plain words, such as "Needs 1.2 gigabytes more"
