# Generated copy of features/plugin-management/plugin-host-unavailable.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Plugin host failure
  If the plugin host cannot start, the Plugins screen says why and the
  library keeps working.

  @wip
  Scenario: Plugin host failure leaves the library usable
    Given the library has the book "Dune"
    And the plugin host could not start with the reason "Built-in plugins are not signed for release"
    When the Plugins screen is opened
    Then the Plugins screen shows "Plugins could not start" with the reason "Built-in plugins are not signed for release"
    And the Library tab still lists the book "Dune"
