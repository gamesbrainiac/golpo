# Generated copy of features/app-shell/launch.feature - do not edit; run tools/bdd/sync-features.sh
@app-shell @widget
Feature: Launch to the library

  @wip
  Scenario: First launch
    Given the app is launched for the first time
    Then the "Library" tab is shown
    And the "Library" empty state is shown

  @wip
  Scenario: Cold start budget
    Given the app is cold started in profile mode on the reference device
    Then the first interactive frame is rendered in under 2 seconds
