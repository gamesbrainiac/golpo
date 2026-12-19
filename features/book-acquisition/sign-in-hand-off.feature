@book-acquisition @domain
Feature: Sign-in hand-off
  An auth-required rejection sends the user to the plugin's sign-in and back to the
  same title, never spending again by itself.

  @wip @SRD-208
  Scenario: Auth required during acquire
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" rejects with "auth-required"
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then the detail message reads "Sign in to Mock Store to continue"
    And the acquisition audit log records no completed spend for "Dracula"

  @wip @SRD-208
  Scenario: Sign-in returns to the title
    Given the enabled account plugin "Mock Store" using the fixture "locked-store"
    And the user opened the details of "Dracula" from "Mock Store"
    When the user signs in to "Mock Store" successfully
    Then the details of "Dracula" from "Mock Store" are shown with a refreshed balance
    And the plugin "Mock Store" receives no acquire call until the user taps the action again

  @wip @SRD-208
  Scenario: Sign-in cancelled
    Given the enabled account plugin "Mock Store" using the fixture "locked-store"
    And the user opened the details of "Dracula" from "Mock Store"
    When the user cancels the sign-in of "Mock Store"
    Then the account of "Mock Store" stays signed out
    And the action "Sign in" is available
    And no error dialog is shown
