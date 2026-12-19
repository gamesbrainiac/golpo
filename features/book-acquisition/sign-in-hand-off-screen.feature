@book-acquisition @widget
Feature: Sign-in hand-off screen
  The sign-in action is read out with the plugin name and has a large target.

  @wip @SRD-213
  Scenario: Sign-in accessible
    Given a screen reader is on
    And the book detail screen of "Dracula" from "Mock Store" is open while the account is signed out
    When a screen reader focuses the sign-in action
    Then it reads "Sign in to Mock Store"
    And the sign-in action has a target of at least 44 points
