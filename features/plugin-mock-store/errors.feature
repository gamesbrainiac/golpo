@plugin-mock-store @tooling
Feature: Error mapping to host codes
  The plugin maps store responses to the host's error codes: 429 to
  rate-limited with the Retry-After value, 5xx to network, timeouts and
  offline to network.

  @wip @REF-512
  Scenario: Rate limited
    Given the mock store plugin is loaded on the harness
    When fault injection makes the store answer 429 with "Retry-After: 30"
    Then the mock store plugin rejects with "rate-limited" and retryAfterSeconds 30

  @wip @REF-512
  Scenario: Server unavailable
    Given the mock store plugin is loaded on the harness
    When the store answers HTTP 503
    Then the mock store plugin rejects with "network" and no reason, the detail in its message

  @wip @REF-512
  Scenario: Slow store
    Given the mock store plugin is loaded on the harness
    When fault injection delays responses beyond the host's fetch timeout
    Then the mock store plugin rejects with "network" reason "timeout"

  @wip @REF-512
  Scenario: Offline
    Given the mock store plugin is loaded on the harness
    When the device is offline
    Then the mock store plugin rejects with "network" reason "offline"
