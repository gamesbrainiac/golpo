@plugin-mock-store @tooling
Feature: Acquire honours the host confirmation
  acquire runs only with the confirmation token the host supplies, sends it as
  the acquisition idempotency key, accepts only the credit method and never
  calls the purchase endpoint from any other entry point.

  @wip @REF-509
  Scenario: Buy with a credit
    Given the mock store plugin is loaded on the harness
    When the host calls acquire('B001', 'credit', { confirmationToken }) with a fresh token
    Then one acquisition request is sent with that token as idempotency key and the result is "owned"

  @wip @REF-509
  Scenario: Insufficient credits
    Given the mock store plugin is loaded on the harness
    When the store answers insufficient-credits
    Then the mock store plugin rejects with "not-entitled" reason "insufficient-credits" and no title becomes owned

  @wip @REF-509
  Scenario: Non-credit method
    Given the mock store plugin is loaded on the harness
    When acquire('B001', 'money') is invoked
    Then the mock store plugin rejects with "plugin-fault" and sends no purchase request

  @wip @REF-509
  Scenario: Missing token
    Given the mock store plugin is loaded on the harness
    When acquire is invoked without a confirmation token
    Then the mock store plugin rejects with "plugin-fault" reason "missing-confirmation" and sends no purchase request

  @wip @REF-509
  Scenario: Retry with a new token after network failure
    Given the mock store plugin is loaded on the harness
    When an acquisition fails with a network error and the host retries with a new token
    Then the plugin first checks the library and returns "owned" without a second charge if the earlier request had succeeded
