@plugin-librivox @tooling
Feature: Rate limiting and politeness
  The plugin does not space its calls; it honours Retry-After and keeps every
  entry-point call to at most 3 requests.

  Scenario: Server asks to slow down
    Given the LibriVox plugin is loaded on the harness
    When the catalogue answers 429 with "Retry-After: 30"
    Then the plugin rejects with "rate-limited" and retryAfterSeconds 30
