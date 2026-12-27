# Generated copy of features/plugin-management/plugin-list.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Plugin list screen
  Settings has a Plugins screen listing each installed plugin with its trust
  badge, capability chips, status and enable toggle.

  Scenario: List shows status
    Given the plugin "Mock Store" is enabled
    And the plugin "Flaky Search" is paused after repeated errors
    When the Plugins screen is opened
    Then the plugin row of "Mock Store" shows its toggle on
    And the plugin row of "Flaky Search" shows "Paused after repeated errors"

  Scenario: Texts capability chip
    Given a screen reader is on
    And the plugin "Gutenberg" declares the capability "texts"
    When the Plugins screen is opened
    Then the plugin row of "Gutenberg" shows the capability chip "Texts"
    And a screen reader reads that chip as "Texts capability"

  Scenario: Empty list
    Given the user has removed every plugin
    When the Plugins screen is opened
    Then the empty state offers "Add plugin" and "Restore built-in plugins"

  @wip
  Scenario: Empty list in the store edition
    Given the store edition offers its plugins and none is installed
    When the Plugins screen is opened
    Then each offered plugin shows its name, a sentence about it and an Install button
    And the Plugins screen offers "Add plugin" and no "Restore built-in plugins"
