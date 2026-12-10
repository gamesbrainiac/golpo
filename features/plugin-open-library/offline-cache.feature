@plugin-open-library @tooling
Feature: Open Library offline behaviour and caching
  Offline, a lookup answered within the last 24 hours is served from the
  plugin's storage; otherwise it fails with a network error and imports go on.

  @wip @REF-306
  Scenario: Offline lookup
    Given the Open Library plugin is loaded on the harness
    When the device is offline and nothing is cached for an Open Library lookup
    Then the Open Library plugin rejects with "network" reason "offline"
    And the book import still completes

  @wip @REF-306
  Scenario: Cached lookup
    Given the Open Library plugin is loaded on the harness
    When the same Open Library lookup was answered 2 hours ago and the device is offline
    Then the cached Open Library candidates are returned
