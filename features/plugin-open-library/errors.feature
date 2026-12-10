@plugin-open-library @tooling
Feature: Open Library rate limiting and error mapping
  HTTP 429 maps to rate-limited with the server's Retry-After, and a server
  error maps to a network error; a lookup sends at most 2 requests.

  @wip @REF-306
  Scenario: Rate limited
    Given the Open Library plugin is loaded on the harness
    When Open Library answers 429 with "Retry-After: 120"
    Then the Open Library plugin rejects with "rate-limited" and retryAfterSeconds 120

  @wip @REF-306
  Scenario: Service error
    Given the Open Library plugin is loaded on the harness
    When Open Library answers 503
    Then the Open Library plugin rejects with "network" reason "server-error"
