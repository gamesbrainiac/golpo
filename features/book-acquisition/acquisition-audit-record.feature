@book-acquisition @domain
Feature: Acquisition audit record
  Every attempt is recorded with its outcome, without secrets, and the history
  outlives the plugin.

  @wip @SRD-202
  Scenario: Completed attempt recorded
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    When a credit acquisition of "Dracula" from "Mock Store" for 1 credit completes
    Then the audit log holds a record with the time, "Dracula", "1 credit", "Sheet" and "Completed"

  @wip @SRD-202
  Scenario: Failed attempt recorded
    Given the enabled account plugin "Mock Store" using the fixture "refusing-store"
    When the acquisition of "Dracula" from "Mock Store" fails with "not-entitled"
    Then the audit log holds a record for "Dracula" with the outcome "Failed" and the code "not-entitled"

  @wip @SRD-202
  Scenario: No secrets stored
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And a credit acquisition of "Dracula" from "Mock Store" for 1 credit completed with the confirmation token "tok-123"
    When the audit records are exported and logged
    Then they contain no confirmation token, cookie or secure-storage value

  @wip @SRD-202
  Scenario: History survives plugin removal
    Given the enabled account plugin "Mock Store" using the fixture "credit-store"
    And a credit acquisition of "Dracula" from "Mock Store" for 1 credit completed
    When the plugin "Mock Store" is removed
    Then the acquisition history still lists "Dracula" from "Mock Store"
