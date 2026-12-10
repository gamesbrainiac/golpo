@plugin-gutenberg @tooling
Feature: Gutenberg offline cache
  Searches from the last hour are served from plugin storage while offline,
  within the 1 MB quota, oldest first out.

  @wip @TXT-411
  Scenario: Cached search offline
    Given the Gutenberg plugin is loaded on the harness
    And the device is offline and the same Gutenberg search ran 5 minutes ago
    When the Gutenberg search is repeated
    Then the cached Gutenberg results are returned

  @wip @TXT-410
  Scenario: Quota respected
    Given the Gutenberg plugin is loaded on the harness
    When the Gutenberg cache would exceed the plugin's storage quota
    Then the oldest cached searches are removed and no quota error reaches the host
