# Generated copy of features/audio-output/nearby-devices-permission.feature - do not edit; run tools/bdd/sync-features.sh
@audio-output @widget
Feature: Nearby devices permission on Android
  The Play on picker asks for the Android Nearby devices permission the first time it opens,
  after a one-line reason and never at launch, so that a row tap moves the sound directly.

  Scenario: Explanation before the Nearby devices prompt
    Given Android with Nearby devices not allowed and the picker never opened before
    When the user opens the picker
    Then a one-line reason with Allow and Not now is shown and no system prompt has appeared yet

  Scenario: Allowed Nearby devices moves playback directly
    Given the Nearby devices explanation is shown and Bluetooth headphones are playing
    When the user taps Allow, accepts the system prompt and taps "This phone"
    Then the Bluetooth device is listed by name and the sound moves to the phone speaker without opening the system switcher

  Scenario: Declined Nearby devices keeps the system switcher
    Given the Nearby devices explanation is shown
    When the user taps Not now and opens the picker again later
    Then the picker still lists the outputs, a row tap opens the system output switcher and the explanation is not shown again

  Scenario: Nearby devices declined for good
    Given the user refused the Nearby devices prompt so that it no longer appears
    When the user opens the picker
    Then a line explains it can be allowed in the system settings and its button opens them
