@plugin-gutenberg @tooling
Feature: Gutenberg error mapping
  Rate limits, server errors and transport failures map to the host's error
  codes.

  @wip @TXT-411
  Scenario: Slow down
    Given the Gutenberg plugin is loaded on the harness
    When the site answers 429 with "Retry-After: 30"
    Then the Gutenberg plugin rejects with "rate-limited" and retryAfterSeconds 30

  @wip @TXT-411
  Scenario: Server error
    Given the Gutenberg plugin is loaded on the harness
    When the site answers 500
    Then the Gutenberg plugin rejects with "network" reason "server-error"

  @wip @TXT-411
  Scenario: Offline
    Given the Gutenberg plugin is loaded on the harness
    And the device is offline and no Gutenberg result is cached
    When a Gutenberg search is made
    Then the Gutenberg plugin rejects with "network" reason "offline"
