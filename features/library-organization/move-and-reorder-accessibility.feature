@library-organization @widget
Feature: Move and reorder without dragging
  Screen reader users reorder through item actions.

  @wip @LIB-305
  Scenario: Reorder without drag
    Given the library has the book "Dune"
    When a screen reader user opens the item actions of "Dune"
    Then the action "Move up" is available
    And the action "Move down" is available
