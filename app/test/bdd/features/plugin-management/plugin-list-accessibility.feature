# Generated copy of features/plugin-management/plugin-list-accessibility.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Plugin list accessibility
  The trust badge and the enable toggle are announced by a screen reader and
  are large enough to hit.

  @wip
  Scenario: Trust badge is accessible
    Given a screen reader is on
    And the plugin "Mock Store" is first-party and enabled
    When a screen reader focuses the plugin row of "Mock Store"
    Then it announces the plugin name, trust level and enabled state together

  @wip
  Scenario: Toggle is accessible
    Given a screen reader is on
    And the plugin "Mock Store" is enabled
    When a screen reader focuses the toggle of "Mock Store"
    Then it reads "Mock Store, on"
    And the toggle is a switch with a 44 pt target
