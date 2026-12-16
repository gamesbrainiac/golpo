@plugin-open-library @tooling
Feature: Recorded fixtures and the enrichment flow
  The plugin ships recorded fixtures so its tests run offline, and an
  imported book is changed only by the user's choice or a match above the
  host threshold.

  Scenario: Offline test run
    Given the Open Library plugin is loaded on the harness
    When the Open Library plugin tests run without network
    Then all Open Library tests pass using fixtures
