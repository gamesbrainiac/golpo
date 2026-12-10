@plugin-gutenberg @tooling
Feature: Gutenberg tests run offline
  The plugin ships recorded fixtures for search, empty search, formats, 429,
  403, 500 and malformed responses, and its tests need no network.

  @wip @TXT-413
  Scenario: Tests run offline
    Given the Gutenberg plugin is loaded on the harness
    When the Gutenberg plugin tests run on a machine without network
    Then all Gutenberg tests pass using fixtures only
