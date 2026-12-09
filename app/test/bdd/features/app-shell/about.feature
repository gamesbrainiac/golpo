# Generated copy of features/app-shell/about.feature - do not edit; run tools/bdd/sync-features.sh
@app-shell @widget
Feature: About and diagnostics

  @wip
  Scenario: Viewing version
    Given the app is running on the "Library" tab
    When I tap the "Settings" destination
    Then the app version and build number are visible
