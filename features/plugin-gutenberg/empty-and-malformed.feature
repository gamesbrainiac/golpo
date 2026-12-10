@plugin-gutenberg @tooling
Feature: Empty and malformed Gutenberg responses
  No matches is an empty result, a malformed record is dropped and logged,
  and an unparseable response is a bad-response fault.

  @wip @TXT-407
  Scenario: No matches
    Given the Gutenberg plugin is loaded on the harness
    When the catalogue returns no entries
    Then searchTexts resolves with empty items and no nextPage

  @wip @TXT-407
  Scenario: One malformed entry
    Given the Gutenberg plugin is loaded on the harness
    When one of ten Gutenberg entries lacks a title
    Then nine Gutenberg items are returned and the drop is logged

  @wip @TXT-407
  Scenario: HTML error page
    Given the Gutenberg plugin is loaded on the harness
    When the site returns an HTML error page with status 200
    Then the Gutenberg plugin rejects with "plugin-fault" reason "bad-response"
