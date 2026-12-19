@book-acquisition @domain
Feature: Host-owned confirmation before spending
  The host asks for confirmation with the cost of the most recent getDetails
  before any acquire call, and records a cancelled attempt.

  @wip @SRD-205
  Scenario: Cancel spends nothing
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the user opened the details of "Dracula" from "Mock Store"
    And the user tapped "Use 1 credit"
    When the user cancels the confirmation
    Then the plugin "Mock Store" receives no acquire call
    And the acquisition audit log records "cancelled" for "Dracula"

  @wip @SRD-205
  Scenario: Stale details are refreshed
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the user opened the details of "Dracula" from "Mock Store"
    And 61 seconds pass on the acquisition clock
    When the user taps "Use 1 credit"
    Then the plugin "Mock Store" receives a second details call for "Dracula"
    And the confirmation shows the refreshed cost of 1 credit

  @wip @SRD-205
  Scenario: Cost changed
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the user opened the details of "Dracula" from "Mock Store"
    And the details of "Dracula" from "Mock Store" now list 2 credits for the method "credit"
    And 61 seconds pass on the acquisition clock
    When the user taps "Use 1 credit"
    Then the confirmation shows the cost of 2 credits with the notice "Cost changed"
    And the plugin "Mock Store" receives no acquire call
