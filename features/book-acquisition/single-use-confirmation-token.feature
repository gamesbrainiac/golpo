@book-acquisition @domain
Feature: Single-use confirmation token
  Every confirmation mints a fresh token that is consumed by one acquire call and
  bound to one title, method and plugin.

  @wip @SRD-206
  Scenario: One token per call
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the user opened the details of "Dracula" from "Mock Store"
    And the user tapped "Use 1 credit"
    When the user confirms the confirmation
    Then the host calls acquire on "Mock Store" exactly once with a token that was not used before

  @wip @SRD-206
  Scenario: Retry needs new confirmation
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" rejects with "network"
    And the user opened the details of "Dracula" from "Mock Store"
    And the user tapped "Use 1 credit" and confirmed
    When the user taps "Try again"
    Then the confirmation is shown for "Dracula" from "Mock Store" costing 1 credit
    And the next acquire call uses a different token than the first

  @wip @SRD-206
  Scenario: Token bound to the acquisition
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And a confirmation token was minted for "Dracula" from "Mock Store"
    When that token is presented for "Carmilla" from "Mock Store"
    Then the host refuses the call
    And the plugin "Mock Store" receives no acquire call

  @wip @SRD-205
  Scenario: Double tap
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the user opened the details of "Dracula" from "Mock Store"
    And the user tapped "Use 1 credit"
    When the user double-taps Confirm
    Then the plugin "Mock Store" receives exactly 1 acquire call
