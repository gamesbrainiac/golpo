# Generated copy of features/unified-search/refreshing-results-screen.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Refreshing results screen
  Results are asked for again by a gesture, by a button and by a key.

  Scenario: Pulling the results down refreshes
    Given the Search tab shows 20 results from "Mock Store"
    When the user pulls the results down
    Then "Mock Store" was asked 2 times

  Scenario: Refresh without a gesture
    Given the Search tab shows 20 results from "Mock Store"
    When a screen reader user presses the button "Refresh results"
    Then "Mock Store" was asked 2 times
    When a keyboard user presses F5 in the search field
    Then "Mock Store" was asked 3 times
