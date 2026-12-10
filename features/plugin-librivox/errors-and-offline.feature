@plugin-librivox @tooling
Feature: Error mapping and offline behaviour
  Server errors and transport failures map to network errors; a recent search
  is served from the plugin's cache when the device is offline.

  @wip @REF-205
  Scenario: Server error
    Given the LibriVox plugin is loaded on the harness
    When the catalogue answers 500
    Then the plugin rejects with "network" reason "server-error"

  @wip @REF-205
  Scenario: Offline with a cached search
    Given the LibriVox plugin is loaded on the harness
    When the device is offline and the same search ran 5 minutes ago
    Then the cached results are returned

  @wip @REF-205
  Scenario: Offline without cache
    Given the LibriVox plugin is loaded on the harness
    When the device is offline and there is no cached result
    Then the plugin rejects with "network" reason "offline"
