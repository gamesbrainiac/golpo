# Generated copy of features/book-acquisition/acquisition-history-clear.feature - do not edit; run tools/bdd/sync-features.sh
@book-acquisition @widget
Feature: Acquisition history clear
  Clearing the acquisition history removes resolved records and keeps unfinished ones.

  Scenario: Acquisition history is cleared
    Given the acquisition history keeps a completed purchase of "Dracula"
    And the acquisition history keeps an unfinished purchase of "Emma"
    When the user taps "Clear acquisition history" on the acquisition history screen and confirms
    And the app restarts
    Then the acquisition history lists only "Emma"
