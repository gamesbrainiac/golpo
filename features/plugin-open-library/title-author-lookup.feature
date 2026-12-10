@plugin-open-library @tooling
Feature: Lookup by title and author
  Without a usable ISBN the plugin searches by title and first author and
  returns at most 10 candidates, best first, with deterministic confidence.

  @wip @REF-304
  Scenario: Ranked candidates
    Given the Open Library plugin is loaded on the harness
    When the host looks up "Dracula" by "Bram Stoker" on Open Library
    Then the Open Library candidates are ordered by confidence and the best exact title and author match is first

  @wip @REF-304
  Scenario: No results
    Given the Open Library plugin is loaded on the harness
    When the Open Library search finds nothing
    Then the Open Library lookup resolves with an empty candidate list

  @wip @REF-304
  Scenario: Same input, same confidence
    Given the Open Library plugin is loaded on the harness
    When the same Open Library lookup runs twice against the same response
    Then both Open Library lookups return identical confidence values and order
