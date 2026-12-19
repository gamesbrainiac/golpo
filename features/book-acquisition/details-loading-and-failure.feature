@book-acquisition @domain
Feature: Details loading and failure
  Details are loaded with getDetails after the header from the search result;
  failures are mapped by error code.

  @wip @SRD-204
  Scenario: Title removed from the store
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the details call of "Mock Store" rejects with "not-entitled" and the reason "not-found"
    When the user opens the details of "Dracula" from "Mock Store"
    Then the detail state is "not-found" with the message "This title is no longer available"
    And no acquisition action is offered

  @wip @SRD-204
  Scenario: Offline
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the device is offline
    When the user opens the details of "Dracula" from "Mock Store"
    Then the detail state is "offline" with the message "Connect to see details and get this book"
    And the header still shows "Dracula" and "Bram Stoker"
    And no acquisition action is offered
