@book-acquisition @domain
Feature: Cost comes from details only
  The cost and methods behind every decision come from getDetails; the search badge
  is informational.

  @wip @SRD-203
  Scenario: Search says free, details say credit
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the plugin "Mock Store" returns the item "Dracula" by "Bram Stoker" with the availability "free"
    And the details of "Dracula" from "Mock Store" list the acquire methods "credit"
    When the user opens the details of "Dracula" from "Mock Store"
    Then the primary action is "Use 1 credit"
    And no acquisition has started

  @wip @SRD-203
  Scenario: Zero or negative cost rejected
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the details of "Dracula" from "Mock Store" list -1 credits for the method "credit"
    When the user opens the details of "Dracula" from "Mock Store"
    Then the host treats the details as invalid and shows an error
    And no spend action is offered

  @wip @SRD-203
  Scenario: Unknown method ignored
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the details of "Dracula" from "Mock Store" list the acquire methods "credit, barter, purchase"
    When the user opens the details of "Dracula" from "Mock Store"
    Then only the method "credit" is offered

  @wip @SRD-203
  Scenario: Non-credit acquire method rejected
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    When the host is asked to acquire "Dracula" from "Mock Store" with the method "purchase"
    Then the host rejects it as a plugin fault
    And nothing is recorded as spent
