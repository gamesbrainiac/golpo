@plugin-librivox-debrid @tooling
Feature: Recorded provider fixtures
  The plugin's tests run on scrubbed fixtures with the placeholder key
  TEST-KEY and make no live request.

  @wip @DBR-402
  Scenario: Fixture scrub check
    When a fixture file contains a TorBox download link with a real-looking token
    Then the fixture check fails and names the file

  @wip @DBR-402
  Scenario: Placeholder token accepted
    When every TorBox link in the fixtures carries "token=TEST-KEY"
    Then the fixture check passes

  @wip @DBR-408
  Scenario: Provider flow on fixtures
    Given the LibriVox plugin is loaded on the harness
    When the plugin's tests run the TorBox and Premiumize flows on the fixtures
    Then they pass with no network access
