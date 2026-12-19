# Generated copy of features/unified-search/results-grouped-by-source-screen.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Results grouped by source screen
  Each section has a header with the source name and a note, shows "No matches"
  when empty and is navigable by heading.

  @wip
  Scenario: Section header names the source
    Given the Search tab shows 20 results from "Mock Store"
    Then the section header shows "Mock Store"
    And its note reads "Mock Store, 20 results"

  @wip
  Scenario: Empty section is explained
    Given the Search tab shows "Mock Store" finished with no results
    Then the section of "Mock Store" shows "No matches"

  @wip
  Scenario: Section headers are navigable
    Given a screen reader is on
    And the Search tab shows 2 results in "In your library" and 20 results from "Mock Store"
    When a screen reader user moves by heading
    Then the headings read "In your library, 2 results" and "Mock Store, 20 results"
