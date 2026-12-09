# Generated copy of features/app-shell/orientation.feature - do not edit; run tools/bdd/sync-features.sh
@app-shell @widget
Feature: Orientation and safe areas

  @wip
  Scenario: Device with a notch
    Given the device has a display cutout
    When the app is running on the "Library" tab in "portrait"
    And the device is rotated to "landscape"
    Then no shell content or control is obscured by the cutout or the system gesture area

  @wip
  Scenario: Rotating to landscape
    Given the app is running on the "Library" tab
    And I scroll the Library list
    When the device is rotated to "landscape"
    Then the "Library" tab is shown
    And the Library list is at the same scroll position
