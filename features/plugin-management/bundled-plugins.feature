@plugin-management @domain
Feature: Bundled first-party plugins
  The first-party plugins ship inside the app binary, are installed on first
  launch without a network, and can be restored after removal.

  @wip @PLG-513
  Scenario: First launch has first-party plugins
    Given a fresh app install with no stored plugins
    And the device is offline
    When the app launches for the first time
    Then the registry lists the bundled first-party plugins as installed and enabled
    And each bundled plugin has the first-party trust level labelled "Golpo"

  @wip @PLG-513
  Scenario: Removed bundled plugin can be restored
    Given a bundled plugin that has stored data
    And the user removes that bundled plugin
    When the user restores the built-in plugins
    Then the bundled version is installed again
    And the restored plugin has fresh, empty data

  @wip @PLG-530
  Scenario: Newer bundled version after an app update
    Given a bundled plugin that has stored data
    When an app update ships a newer first-party-signed version of that plugin with the same permissions
    And the app launches after that update
    Then the newer version replaces the installed one
    And the plugin's data and sign-in are kept
