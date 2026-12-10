@plugin-librivox @tooling
Feature: Rate limiting and politeness
  The plugin spaces its catalogue requests, honours Retry-After and keeps
  every entry-point call to at most 3 requests.

  @wip @REF-205
  Scenario: Server asks to slow down
    Given the LibriVox plugin is loaded on the harness
    When the catalogue answers 429 with "Retry-After: 30"
    Then the plugin rejects with "rate-limited" and retryAfterSeconds 30

  @wip @REF-205
  Scenario: Burst of searches
    Given the LibriVox plugin is loaded on the harness
    When the host issues two searches in quick succession
    Then the second request to the catalogue starts at least 1 second after the first
