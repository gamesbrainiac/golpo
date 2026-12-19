@book-acquisition @domain
Feature: Confirmation cannot be skipped
  Every credit spend goes through the host confirmation.

  @wip @SRD-205
  Scenario: Sheet always shown
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit"
    Then the confirmation is shown for "Dracula" from "Mock Store" costing 1 credit
    And the plugin "Mock Store" receives no acquire call until the user confirms
