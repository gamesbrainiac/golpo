# Generated copy of features/app-shell/theme.feature - do not edit; run tools/bdd/sync-features.sh
@app-shell @widget
Feature: Theme

  @wip
  Scenario: Following the system
    Given the theme setting is "System"
    And the device is in "dark" mode
    When the device switches to "light" mode
    Then the app uses the "light" theme without restart

  @wip
  Scenario: Explicit choice persists
    Given the device is in "light" mode
    When I select the "Dark" theme setting
    And the app is restarted
    Then the app uses the "dark" theme
