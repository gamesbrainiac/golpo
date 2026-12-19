# Generated copy of features/unified-search/search-screen-accessibility-and-states.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Search screen accessibility and states
  The field is labelled, results change without moving focus, and an empty
  state explains what to do when no source returns results.

  @wip
  Scenario: No results anywhere
    Given every source finished with no results for "dracula"
    Then the screen shows "No results for dracula"
    And the suggestions "Check the spelling" and "Add a plugin" are shown

  @wip
  Scenario: Clear control
    Given the search field holds "dracula" with a search in flight
    When the user activates "Clear search"
    Then the search field is empty
    And the in-flight queries are cancelled
    And the recent searches are shown

  @wip
  Scenario: Field labelled and sized
    Given a screen reader is on
    When a screen reader focuses the search field
    Then it reads "Search books"
    And the search field and the clear button have targets of at least 44 points

  @wip
  Scenario: Keyboard does not hide results
    Given a phone 320 points wide at 200% text scale
    And the on-screen keyboard is visible
    Then the search field and the first result remain visible
    And the results can be scrolled
