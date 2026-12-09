@app-shell @widget
Feature: Landscape navigation

  @wip @FND-409
  Scenario: Navigation rail in landscape
    Given the app is running on the "Library" tab
    When the device is rotated to "landscape"
    Then the destinations Library, Search, Downloads and Settings appear in a rail on the leading edge
    And the bottom bar is not shown

  @wip @FND-409
  Scenario: Rail accessibility
    Given the app is running on the "Library" tab
    And the device is rotated to "landscape"
    When a screen reader user moves focus across the rail
    Then each destination is announced with its name, its role and whether it is selected
    And each destination target is at least 44 by 44 points
