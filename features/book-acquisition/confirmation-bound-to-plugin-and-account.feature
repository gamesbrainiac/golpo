@book-acquisition @domain
Feature: Confirmation bound to the plugin version and the account
  A confirmation is good only for the plugin version and the account the user saw.

  Scenario: Plugin updated after the confirmation
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the user opened the details of "Dracula" from "Mock Store"
    And the user tapped "Use 1 credit"
    When "Mock Store" is updated between Confirm and the spend
    Then the plugin "Mock Store" receives no acquire call
    And no attempt for "Dracula" is recorded as spent
    And the user must confirm "Use 1 credit" again before the plugin "Mock Store" is called

  Scenario: Account changed after the confirmation
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the user opened the details of "Dracula" from "Mock Store"
    And the user tapped "Use 1 credit"
    When another account with 9 credits signs in to "Mock Store" between Confirm and the spend
    Then the plugin "Mock Store" receives no acquire call
    And the balance shown is "9 credits"
