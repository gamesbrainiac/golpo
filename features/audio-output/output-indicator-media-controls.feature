@audio-output @domain
Feature: Output indicator in system media controls
  The Android media notification shows the output icon. The iOS lock screen cannot.

  @wip @PLY-703
  Scenario: Android notification
    Given Android and audio plays on a Cast speaker named "Kitchen"
    When the media notification is shown
    Then it shows the speaker icon and not text alone

  @wip @PLY-703
  Scenario: iOS lock screen
    Given iOS and audio plays on a Bluetooth device
    When the lock screen card is shown
    Then it shows no output icon and the player still shows it
