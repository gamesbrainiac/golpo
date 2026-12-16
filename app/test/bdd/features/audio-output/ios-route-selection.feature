# Generated copy of features/audio-output/ios-route-selection.feature - do not edit; run tools/bdd/sync-features.sh
@audio-output @widget
Feature: Route selection on iOS
  Bluetooth and AirPlay are chosen in the system route picker. Golpo lists only Cast
  speakers as rows of its own.

  @wip
  Scenario: iOS Bluetooth
    Given the app runs on iOS
    When the user chooses to change to a Bluetooth or AirPlay output
    Then the system route picker is presented and Golpo shows no row of its own for them

  @wip
  Scenario: iOS Cast row
    Given the app runs on iOS and a Cast speaker is found
    When the picker is open
    Then Golpo lists the Cast speaker as its own row
