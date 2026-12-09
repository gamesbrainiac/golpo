# Generated copy of features/library-organization/sort-accessibility.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Sort control accessibility
  The sort control announces the current sort and is easy to hit.

  @wip
  Scenario: Sort control accessibility
    Given the library has the book "Dune"
    And the sort is "title"
    When a screen reader focuses the sort control
    Then the screen reader announces the current sort "title"
    And the sort control is at least 44 points high and wide
