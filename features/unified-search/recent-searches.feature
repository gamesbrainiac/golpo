@unified-search @domain
Feature: Recent searches
  The ten most recent distinct queries are kept on the device; duplicates move to
  the top and the user can clear them or turn history off.

  Scenario: Duplicates move to the top
    Given the recent searches were recorded in this order: "dracula", "emma" and "ulysses"
    When the user submits the query "dracula"
    Then the recent searches read, most recent first, "dracula", "ulysses" and "emma"
    And "dracula" appears once in the recent searches

  Scenario: Clear history
    Given the recent searches were recorded in this order: "dracula", "emma" and "ulysses"
    When the user clears all recent searches and confirms
    And the app restarts for search
    Then the recent searches are empty

  Scenario: History off
    Given the recent searches were recorded in this order: "dracula", "emma" and "ulysses"
    When the user turns off "Save search history"
    And the user submits the query "carmilla"
    Then the recent searches are empty
