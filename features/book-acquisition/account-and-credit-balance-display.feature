@book-acquisition @domain
Feature: Account and credit balance display
  A balance that cannot be refreshed is labelled instead of hidden.

  @wip @SRD-204
  Scenario: Balance unavailable
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the last known balance of "Mock Store" is 2 credits, updated yesterday
    And the account call of "Mock Store" rejects with "network"
    When the user opens the details of "Dracula" from "Mock Store"
    Then the balance label reads "2 credits, last updated yesterday"
