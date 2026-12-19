@plugin-management @tooling @e2e
Feature: Plugin management journey
  An integration test on the Android emulator and the iOS simulator walks the
  conformance fixture plugin through its whole life in the real app: install
  from a file, consent, enable, a gateway search, disable, an update with a
  permission diff, and removal.

  @extra @wip @PLG-702
  Scenario: Plugin management journey
    When the integration test installs the conformance fixture plugin from a file and accepts the consent screen
    And the test enables the plugin and runs a gateway search that the plugin answers
    And the test disables the plugin, installs the fixture update that asks for a new permission and approves the permission diff
    And the test removes the plugin
    Then the search showed the plugin's results, the update applied only after approval, and the removal left no plugin data behind
