@plugin-sdk @tooling
Feature: SDK works offline and tracks API versions
  After installation the CLI and harness need no network, and a manifest newer
  than the SDK's target minor is flagged.

  Scenario: Offline build and test
    Given a plugin project declaring the capabilities "search"
    And the machine has no network access
    When the author successfully runs "golpo-plugin build"
    And the author successfully runs "golpo-plugin test"
    And the author successfully runs "golpo-plugin pack --out plugin.golpo"
    Then all commands succeeded
    And no network connection was attempted

  Scenario: Newer API minor warns
    Given a plugin project declaring the capabilities "search"
    And the manifest sets "apiVersion" to "1.9"
    And the SDK targets host API minor "1.2"
    When the author runs "golpo-plugin validate"
    Then the output warns that types for API version "1.9" are unavailable
