# Generated copy of features/library-organization/search-results.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Search results display
  The search field shows results, a no-results message and restores the browsing state when cleared.

  @wip
  Scenario: No results
    Given the library has the book "Dune"
    When the user types "zzz" into the search field
    Then a no-results message is shown

  @wip
  Scenario: Clear search
    Given the library is browsing the folder "Sci-fi" sorted by "author"
    And the user has typed "dun" into the search field
    When the user clears the search field
    Then the folder "Sci-fi" is shown again sorted by "author"
