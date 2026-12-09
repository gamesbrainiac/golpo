@app-shell @widget
Feature: About and diagnostics

  @wip @FND-410
  Scenario: Viewing version
    Given the app is running on the "Library" tab
    When I tap the "Settings" destination
    Then the app version and build number are visible
