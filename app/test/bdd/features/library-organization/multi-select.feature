# Generated copy of features/library-organization/multi-select.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Multi-select actions
  Several items can be selected and acted on at once.

  @wip
  Scenario: Enter selection mode
    Given the library has the book "Dune"
    When the user long-presses the row of "Dune"
    Then selection mode is active with "Dune" selected
    And the selection count 1 is shown

  @wip
  Scenario: Bulk mark finished
    Given the library has the books "Dune", "Emma" and "Ulysses" at 10% progress
    And the user selects the rows of "Dune", "Emma" and "Ulysses"
    When the user chooses "Mark finished" for the selection
    Then the row of "Dune" shows the text "100%"
    And the row of "Emma" shows the text "100%"
    And the row of "Ulysses" shows the text "100%"

  @wip
  Scenario: Selection accessibility
    Given the library has the book "Dune"
    And selection mode is active with "Dune" selected
    When a screen reader focuses the row of "Dune"
    Then the screen reader announces "selected" for the row of "Dune"
    And the row of "Dune" exposes a select action
