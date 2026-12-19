@book-acquisition @domain
Feature: Entitlement and credit outcomes
  The host maps acquisition outcomes to its own behaviour and verifies ownership
  with getDownload before any download starts.

  @wip @SRD-206
  Scenario: Insufficient credits
    Given the enabled account plugin "Mock Store" using the fixture "refusing-store"
    And the acquire call of "Mock Store" rejects with "not-entitled" and the reason "insufficient-credits"
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then the detail message reads "Not enough credits"
    And the balance of "Mock Store" is refreshed
    And no purchase action is offered

  @wip @SRD-206
  Scenario: Already owned
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" rejects with "not-entitled" and the reason "already-owned"
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then the host verifies "Dracula" with getDownload on "Mock Store"
    And the download of "Dracula" starts without a second spend

  @wip @SRD-206
  Scenario: Owned claim not verified
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And the acquire call of "Mock Store" resolves with the status "owned"
    And the getDownload call of "Mock Store" rejects with "not-entitled"
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then the detail message reads "The store did not confirm this title"
    And the acquisition audit log records "unverified" for "Dracula"

  @wip @SRD-206
  Scenario: Unknown reason
    Given the enabled account plugin "Mock Store" using the fixture "refusing-store"
    And the acquire call of "Mock Store" rejects with "not-entitled" and a reason of 300 characters
    And the user opened the details of "Dracula" from "Mock Store"
    When the user taps "Use 1 credit" and confirms
    Then the detail message reads "You can't get this title with this account"
    And the reason text is shown as plain text truncated to 200 characters
