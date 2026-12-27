@plugin-sdk @tooling
Feature: Request log in the test harness
  The mock host records the same request entries as the app, and a failed test
  prints them.

  @NRL-301
  Scenario: Missing fixture is explained
    Given a plugin test that fetches an address without a fixture
    When the plugin test fails
    Then the output lists the requests of that test in order
    And the output names the address that had no fixture

  @NRL-301
  Scenario: Refused host is explained
    Given a plugin test that fetches a host that is missing from permissions.network
    When the plugin test fails
    Then the output names the host and says it is missing from permissions.network

  @NRL-301
  Scenario: Secrets are hidden in the printed requests
    Given a plugin test that fetches an address with a token parameter
    When the plugin test fails
    Then the output shows the parameter as redacted
