@plugin-gutenberg @tooling
Feature: Gutenberg site policy compliance
  The plugin uses only the catalogue and file locations the site's policy
  permits and stops asking when the site blocks it.

  @wip @TXT-410
  Scenario: Block response
    Given the Gutenberg plugin is loaded on the harness
    When the site answers 403 to a catalogue request
    Then the Gutenberg plugin rejects with "rate-limited" reason "blocked" with retryAfterSeconds of 3600 and sends no further catalogue request in that window

  @wip @TXT-409
  Scenario: Only declared endpoints
    Given the Gutenberg plugin is loaded on the harness
    When the Gutenberg plugin runs against its recorded fixtures
    Then every request URL matches the documented catalogue and file endpoints and nothing else
