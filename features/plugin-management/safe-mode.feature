@plugin-management @domain
Feature: App Store-safe mode
  In App Store-safe mode only the bundled plugins can be installed; nothing
  is fetched from outside.

  @wip @PLG-513
  Scenario: Opening a package file in safe mode
    Given App Store-safe mode is on
    When a plugin package file is shared to the app
    Then the install is declined with the message "Installing plugins from files isn't available in this version"
    And nothing is staged

  @wip @PLG-513
  Scenario: No remote catalogue in safe mode
    Given App Store-safe mode is on
    And the device is online
    When the add-plugin sources are resolved
    Then no request is made to any plugin directory or package host
