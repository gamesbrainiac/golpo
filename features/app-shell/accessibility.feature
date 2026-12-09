@app-shell @widget
Feature: Accessibility baseline

  @wip @FND-405
  Scenario: Screen reader navigation
    Given the app is running on the "Library" tab
    When a screen reader user moves focus across the navigation bar
    Then each destination is announced with its name, its role and whether it is selected

  @wip @FND-409
  Scenario: Large text
    Given the system text scale is 200%
    When the app is running on the "Library" tab
    Then no shell text is clipped or overlaps
    And all destinations remain reachable
