@book-acquisition @domain
Feature: Primary action selection
  The host picks the primary action from getDetails, getAccount and the library,
  never from the search badge alone.

  @wip @SRD-203
  Scenario: In library
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the library contains the book "Dracula" recorded with the source plugin "Mock Store" and item id "d1"
    When the user opens the details of "Dracula" from "Mock Store"
    Then the primary action is "Play"
    And no download or acquisition action is offered

  @wip @SRD-203
  Scenario: Owned title downloads
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the account of "Mock Store" reports the title "Dracula" as owned
    When the user opens the details of "Dracula" from "Mock Store"
    Then the primary action is "Download"

  @wip @SRD-203
  Scenario: Credit title with enough credits
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the account of "Mock Store" has a balance of 3 credits
    And the details of "Dracula" from "Mock Store" list 1 credit for the method "credit"
    When the user opens the details of "Dracula" from "Mock Store"
    Then the primary action is "Use 1 credit"

  @wip @SRD-206
  Scenario: Search badge cannot grant ownership
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the plugin "Mock Store" returns the item "Dracula" by "Bram Stoker" with the availability "owned"
    And the getDownload call of "Mock Store" rejects with "not-entitled"
    When the user opens the details of "Dracula" from "Mock Store"
    Then the primary action is "Use 1 credit"
    And no purchase is recorded for "Dracula"
