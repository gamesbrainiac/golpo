# Generated copy of features/unified-search/search-history-settings.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Search history in Settings
  Search history has no switch for saving it; Settings offers a button that clears it.

  Scenario: History is cleared from Settings
    Given the search history holds "dracula", "emma" and "ulysses"
    When the user taps "Clear search history" in Settings and confirms
    And the app restarts
    Then the search history is empty
