# Generated copy of features/book-acquisition/confirmation-bound-to-plugin-and-account-screen.feature - do not edit; run tools/bdd/sync-features.sh
@book-acquisition @widget
Feature: Confirmation bound to the plugin version and the account screen
  The host closes an open confirmation when it is no longer good, and says why.

  Scenario: Open confirmation closes when the plugin or its account changes
    Given a screen reader is on
    And the book detail screen of "Dracula" from "Mock Store" is open with a balance of 3 credits
    And the user taps "Use 1 credit"
    When the account of "Mock Store" changes to one with 9 credits
    Then the confirmation closes and "Nothing was spent: your Mock Store account may have changed. Confirm again." is shown and announced once
    And the balance "9 credits" is shown
