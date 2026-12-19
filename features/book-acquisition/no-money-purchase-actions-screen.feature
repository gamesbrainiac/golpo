@book-acquisition @widget
Feature: No money purchase actions screen
  Every action states its exact credit cost and is large enough to hit.

  @wip @SRD-213
  Scenario: Accessible actions
    Given a screen reader is on
    And the book detail screen of "Dracula" from "Mock Store" is open with a balance of 3 credits
    When a screen reader focuses each action
    Then each action label states the exact credit cost "Use 1 credit"
    And each action has a target of at least 44 points
