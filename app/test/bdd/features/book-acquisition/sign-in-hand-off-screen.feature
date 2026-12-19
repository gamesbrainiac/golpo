# Generated copy of features/book-acquisition/sign-in-hand-off-screen.feature - do not edit; run tools/bdd/sync-features.sh
@book-acquisition @widget
Feature: Sign-in hand-off screen
  The sign-in action is read out with the plugin name and has a large target.

  @wip
  Scenario: Sign-in accessible
    Given a screen reader is on
    And the book detail screen of "Dracula" from "Mock Store" is open while the account is signed out
    When a screen reader focuses the sign-in action
    Then it reads "Sign in to Mock Store"
    And the sign-in action has a target of at least 44 points
