# Generated copy of features/book-acquisition/details-loading-and-failure-screen.feature - do not edit; run tools/bdd/sync-features.sh
@book-acquisition @widget
Feature: Details loading and failure screen
  The header from the search result appears at once; a network failure keeps it
  and offers a retry.

  @wip
  Scenario: Instant header
    Given the details call of "Mock Store" has not resolved
    When the user taps the search result "Dracula" by "Bram Stoker" from "Mock Store"
    Then "Dracula" and "Bram Stoker" are visible
    And a loading state is shown for the details

  @wip
  Scenario: Network failure offers retry
    Given the details call of "Mock Store" rejects with "network"
    When the user taps the search result "Dracula" by "Bram Stoker" from "Mock Store"
    Then the screen shows an error naming "Mock Store" with the action "Try again"
    And "Dracula" and "Bram Stoker" are visible
