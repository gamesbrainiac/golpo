# Generated copy of features/plugin-host-api/entry-points-credit-alert.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-host-api @widget
Feature: Credit alert accessibility
  The alert shown for an unexplained credit drop can be used with a screen reader.

  @wip
  Scenario: Alert is accessible
    Given a credit alert for "Mock Store" naming 2 lost credits
    And a screen reader is on
    When a screen reader focuses the alert
    Then it reads the plugin name and the credits lost
    And the "Review plugin" action has a 44 pt target
