@settings-overview @widget
Feature: Overview and page side by side
  Mirrors the requirement "Overview and page side by side" of the settings-overview spec.

  @wip @SET-102
  Scenario: A tap changes the page beside the list
    When the window is wide and the listener taps Plugins
    Then the Plugins page shows beside the list and its row is marked as selected

  @wip @SET-102
  Scenario: Turning the device keeps the page
    When the Downloads page is open beside the list and the window becomes narrow
    Then the Downloads page is open alone and going back shows the overview
