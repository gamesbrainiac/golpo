@plugin-librivox @tooling
Feature: Recorded-fixture test coverage
  The plugin ships recorded HTTP fixtures, so its tests run in CI without
  network access.

  @wip @REF-208
  Scenario: Tests run offline
    Given the LibriVox plugin is loaded on the harness
    When the plugin tests run on a machine without network
    Then all pass using fixtures only
