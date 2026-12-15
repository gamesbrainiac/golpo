@plugin-librivox @tooling
Feature: Error mapping and offline behaviour
  Server errors and transport failures map to network errors; a recent search
  is served from the plugin's cache, which is what an offline device gets.

  Scenario: Server error
    Given the LibriVox plugin is loaded on the harness
    When the catalogue answers 500
    Then the plugin rejects with "network" and no reason

  Scenario: Offline with a cached search
    Given the LibriVox plugin is loaded on the harness
    When the device is offline and the same search ran 5 minutes ago
    Then the cached results are returned

  Scenario: Offline without cache
    Given the LibriVox plugin is loaded on the harness
    When the device is offline and there is no cached result
    Then the plugin rejects with "network" reason "offline"
