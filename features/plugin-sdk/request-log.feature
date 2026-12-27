@plugin-sdk @tooling
Feature: Request log in the test harness
  The mock host records the same request entries as the app, and a failed test
  prints them.

  @wip @NRL-301
  Scenario: Missing fixture is explained
    Given a plugin test that fetches an address without a fixture
    When the plugin test fails
    Then the output lists the requests of that test in order
    And the output names the address that had no fixture
