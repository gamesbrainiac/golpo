@plugin-open-library @tooling
Feature: Recorded fixtures and the enrichment flow
  The plugin ships recorded fixtures so its tests run offline, and an
  imported book is changed only by the user's choice or a match above the
  host threshold.

  @wip @REF-307
  Scenario: Offline test run
    Given the Open Library plugin is loaded on the harness
    When the Open Library plugin tests run without network
    Then all Open Library tests pass using fixtures

  @wip @REF-308
  Scenario: Low confidence needs the user
    Given the Open Library plugin is loaded on the harness
    When the best Open Library candidate has confidence below the host threshold
    Then the book is not changed until the user chooses an Open Library candidate
