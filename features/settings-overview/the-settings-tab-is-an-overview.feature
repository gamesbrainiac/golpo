@settings-overview @widget
Feature: The Settings tab is an overview
  Mirrors the requirement "The Settings tab is an overview" of the settings-overview spec.

  @wip @SET-101
  Scenario: Every section has a row with its own icon
    When the listener opens the Settings tab
    Then each section of the edition has one row with its name and an icon that no other row has

  @wip @SET-101
  Scenario: The overview fits large text
    When the text size is 200 percent
    Then every name and state line is readable in full and every row opens its page
