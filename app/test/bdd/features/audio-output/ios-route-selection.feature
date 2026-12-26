# Generated copy of features/audio-output/ios-route-selection.feature - do not edit; run tools/bdd/sync-features.sh
@audio-output @widget
Feature: Route selection on iOS
  Bluetooth and AirPlay are chosen in the system route picker. Golpo lists only the
  current route and this phone as rows of its own, and never Cast: there is no Cast on iOS.

  The first scenario needs a real iPhone: only a device shows the system's route
  picker opening when its button (Apple's route picker view, task 7.6) is touched,
  see check 92 in docs/playback-device-checklist.md. The widget test
  app/test/platform/route_picker_view_test.dart covers what Flutter can show: one
  labelled button over the native view, no row of Golpo's own for Bluetooth or
  AirPlay, and none of this on Android.

  @owner-run
  Scenario: iOS Bluetooth
    Given the app runs on iOS
    When the user chooses to change to a Bluetooth or AirPlay output
    Then the system route picker is presented and Golpo shows no row of its own for them

  Scenario: iOS never offers Cast
    Given the app runs on iOS and a Cast speaker is found
    When the picker is open
    Then Golpo lists no Cast row, starts no search for Cast devices and asks for no local network access
