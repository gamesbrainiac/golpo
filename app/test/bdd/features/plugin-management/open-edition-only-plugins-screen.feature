# Generated copy of features/plugin-management/open-edition-only-plugins-screen.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Audnexus on the Add plugin screen
  Golpo Open lists Audnexus below its built-in plugins, with an Install button.

  Scenario: Installing Audnexus asks first
    Given Golpo Open offers Audnexus and it is not installed
    When the user opens "Add plugin"
    And the user taps Install on the offered plugin "Audnexus"
    Then the consent screen shows the badge "Golpo" and the websites of Audnexus
    And no offered plugin is installed
    When the user accepts the consent screen
    Then the offered plugin "Audnexus" is installed and enabled
