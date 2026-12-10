@mock-store @tooling
Feature: Fault injection and reset
  A control-token-protected admin interface switches faults on per account or
  globally and resets the service to its seed state.

  @wip @REF-412
  Scenario: Inject a rate limit
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    When a test enables 429 with "Retry-After: 30" for account "reader"
    Then that account's API calls answer 429 with that header until the fault is cleared

  @wip @REF-412
  Scenario: Corrupt file
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the account has bought 1 credit-eligible title
    And the test enables the "corrupt-file" fault for account "reader"
    When the corrupt-file fault is enabled and a client downloads the file
    Then the bytes do not match the digest delivered by the licence

  @wip @REF-412
  Scenario: Reset restores seed data
    Given the mock store is running with its seed data
    And the seeded account "reader" with 3 credits is signed in
    And the account has bought 1 credit-eligible title
    And the test enables the "rate-limit" fault for account "reader"
    When a test calls reset after purchases and faults
    Then balances, ownership and faults return to the seed state

  @wip @REF-412
  Scenario: Admin needs the token
    Given the mock store is running with its seed data
    When a client calls the admin interface without the control token
    Then the store answers 401
