@plugin-management @domain
Feature: Unsupported API version handling
  A plugin that needs a newer API is refused at install, and an installed
  plugin whose API major is dropped by an app update stops being called.

  @wip @PLG-513
  Scenario: Plugin needs newer app
    Given the host supports API "1.0"
    When the user installs a plugin with apiVersion "2.0"
    Then the install is refused with the message "This plugin needs a newer version of Golpo"
    And nothing is staged

  @wip @PLG-513
  Scenario: Installed plugin becomes incompatible
    Given an installed account plugin with apiVersion "1.0" that has stored sign-in data
    When an app update drops support for API major "1"
    Then the plugin state is "Needs update"
    And the plugin receives no calls
    And the plugin's account data is retained
