@book-acquisition @domain
Feature: No money purchase actions
  Prices and money purchase routes are never offered; a title that credits cannot
  pay for is explained instead.

  @wip @SRD-203
  Scenario: No credits
    Given the enabled account plugin "Mock Store" using the fixture "empty-wallet-store"
    And the details of "Dracula" from "Mock Store" list 1 credit for the method "credit"
    When the user opens the details of "Dracula" from "Mock Store"
    Then the primary action explanation is "You have 0 credits"
    And no spend action is offered
    And no price is shown

  @wip @SRD-203
  Scenario: Purchase method ignored
    Given the enabled account plugin "Mock Store" using the fixture "barter-store"
    And the details of "Dracula" from "Mock Store" list the acquire methods "purchase"
    And the details of "Dracula" from "Mock Store" include the price "9.99"
    When the user opens the details of "Dracula" from "Mock Store"
    Then no purchase action is offered
    And no price is shown
