@audio-output @domain
Feature: Route selection on Android
  Android uses the system output switcher or MediaRouter to select an output.

  @wip @PLY-718
  Scenario: Android switch
    Given the app runs on Android and a Bluetooth device is connected
    When the user picks it in "Play on"
    Then audio moves to it through the system output switcher or MediaRouter

  @wip @PLY-718
  Scenario: Android switch back to the device speaker
    Given the app runs on Android and a Bluetooth output is current
    When the user chooses the row for this device in "Play on"
    Then playback moves to the device's speaker, continues from the same position without pausing, and the Output control shows the phone kind

  @wip @PLY-718
  Scenario: Older Android
    Given the platform cannot route programmatically to the chosen device
    When the user picks it
    Then the system output switcher opens
