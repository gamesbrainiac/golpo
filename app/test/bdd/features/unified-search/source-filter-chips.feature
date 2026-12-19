# Generated copy of features/unified-search/source-filter-chips.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Source filter chips
  One chip per source, exactly one selected, resetting to "All" on a new query.

  @wip
  Scenario: Filter to one source
    Given the Search tab shows results from the library and from "Mock Store"
    When the user selects the chip "Mock Store"
    Then only the section of "Mock Store" is shown

  @wip
  Scenario: Chip shows source problems
    Given the Search tab shows "Mock Store" in an error state
    Then the chip "Mock Store" shows a warning mark
    And its label reads "Mock Store, problem"

  @wip
  Scenario: Chips are accessible
    Given a screen reader is on
    And a phone 320 points wide at 200% text scale
    And the Search tab shows the chip row
    Then every chip has a target of at least 44 points
    And no chip is clipped
    And the selected chip is announced as selected

  @wip
  Scenario: Selection resets on new query
    Given the Search tab shows results with the chip "Mock Store" selected
    When the user changes the query text to "stoker"
    Then the chip "All" is selected
