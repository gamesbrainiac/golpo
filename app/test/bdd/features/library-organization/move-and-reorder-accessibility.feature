# Generated copy of features/library-organization/move-and-reorder-accessibility.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Move and reorder without dragging
  Screen reader users reorder through item actions.

  @wip
  Scenario: Reorder without drag
    Given the library has the book "Dune"
    When a screen reader user opens the item actions of "Dune"
    Then the action "Move up" is available
    And the action "Move down" is available
