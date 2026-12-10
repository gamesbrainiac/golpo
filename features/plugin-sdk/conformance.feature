@plugin-sdk @tooling
Feature: Conformance suite per capability
  The conformance suite checks every declared capability and nothing else.

  Scenario: Passing plugin
    Given a test plugin declaring "search" that returns valid pages with stable ids
    When the author runs "golpo-plugin test --conformance"
    Then the suite reports all "search" checks as passed

  Scenario: Failing check names the rule
    Given a test plugin whose "search" runs:
      """
      throw 'boom';
      """
    When the author runs "golpo-plugin test --conformance"
    Then the suite fails the "error-taxonomy" check and explains that "host.PluginError" must be used

  Scenario: Only declared capabilities are checked
    Given a plugin project declaring only the capability "metadata"
    When the author runs "golpo-plugin test --conformance"
    Then the command succeeds
    And no search, source or account checks are run
