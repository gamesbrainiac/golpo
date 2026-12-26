@plugin-librivox @tooling
Feature: Recorded-fixture test coverage
  The plugin ships recorded HTTP fixtures, so its tests run in the local gate
  without network access.

  Scenario: Tests run offline
    Given the LibriVox plugin is loaded on the harness
    When the plugin tests run on a machine without network
    Then all pass using fixtures only
