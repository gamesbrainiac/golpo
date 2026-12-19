# Generated copy of features/book-acquisition/account-and-credit-balance-display-screen.feature - do not edit; run tools/bdd/sync-features.sh
@book-acquisition @widget
Feature: Account and credit balance display screen
  The account area shows the balance, a sign-in prompt, or nothing for a plugin
  without an account.

  @wip
  Scenario: Balance shown
    Given the book detail screen of "Dracula" from "Mock Store" is open with a balance of 2 credits updated just now
    Then the screen shows "2 credits" and the time it was updated

  @wip
  Scenario: Signed out
    Given the book detail screen of "Dracula" from "Mock Store" is open while the account is signed out
    Then the screen shows "Sign in to Mock Store" instead of a balance
    And the credit action is not offered

  @wip
  Scenario: Plugin without account
    Given the book detail screen of "Carmilla" from "Fast Store" is open and the plugin has no account capability
    Then no account area is shown
    And no balance is shown
