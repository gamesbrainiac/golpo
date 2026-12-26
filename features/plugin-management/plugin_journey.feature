@plugin-management @tooling @e2e
Feature: Plugin management journey
  An integration test (app/integration_test/plugin_journey_test.dart) walks the
  conformance fixture plugin through its whole life in the real app: install
  from a file, consent, enable, a gateway search, disable, an update with a
  permission diff, and removal. The host runs it here, through
  app/test/e2e/plugin_journey_test.dart; `make e2e-android` runs the same file
  on a tablet and `make e2e-ios` on an iOS simulator (docs/device-tests.md).

  @extra
  Scenario: Plugin management journey
    When the integration test installs the conformance fixture plugin from a file and accepts the consent screen
    And the test enables the plugin and runs a gateway search that the plugin answers
    And the test disables the plugin, installs the fixture update that asks for a new permission and approves the permission diff
    And the test removes the plugin
    Then the search showed the plugin's results, the update applied only after approval, and the removal left no plugin data behind
