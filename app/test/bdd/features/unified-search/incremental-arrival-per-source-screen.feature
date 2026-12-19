# Generated copy of features/unified-search/incremental-arrival-per-source-screen.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Incremental arrival per source screen
  Late sections do not move content on screen and are announced politely.

  @wip
  Scenario: Late arrival does not move content
    Given the Search tab shows the library results for "dracula"
    And the user has scrolled the results by 120 points
    When the section of "Mock Store" arrives
    Then the items already on screen keep their position

  @wip
  Scenario: Arrival is announced politely
    Given a screen reader is on
    And the Search tab is waiting for "Mock Store"
    When the section of "Mock Store" arrives with 20 results
    Then a polite announcement reads "Mock Store, 20 results"
    And focus does not move
