@plugin-management @domain
Feature: Updates that change any-website access
  Gaining any-website access needs the user's consent. Losing it does not.

  Scenario: Update that adds any website asks again
    Given an installed signed plugin that is running
    When an update adds the network domain "*"
    Then the permission change says the plugin can contact any website
    And the old version keeps running until the update is approved

  Scenario: Update that drops any website needs no consent
    Given an installed signed plugin at version "1.2.0" that may contact any website
    When an update from the pinned key replaces any website with "api.example.org"
    Then the update is applied with a single confirmation and lists the lost access only

  Scenario: Built-in plugin that adds any website waits for the user
    Given the built-in LibriVox plugin from before it asked for any website, with a setting and a key the user entered
    When the app launches with the version that asks for any website
    Then the older version is still installed and enabled
    And the app offers the newer built-in version

  Scenario: Approved built-in update keeps settings and keys
    Given the built-in LibriVox plugin from before it asked for any website, with a setting and a key the user entered
    And the app launches with the version that asks for any website
    When the user approves the update of the built-in plugin
    Then the user was asked about any-website access only
    And the newer built-in version is installed and enabled
    And the setting and the key are kept
