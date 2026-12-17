@audio-output @domain
Feature: Remember the last output
  The last output of each kind is remembered and offered first in the picker, and remote
  playback never starts by itself at launch.

  @wip @PLY-708
  Scenario: Last Cast speaker
    Given the user last cast to "Kitchen"
    When the picker opens and "Kitchen" is available
    Then it is listed first among Cast devices

  @wip @PLY-709
  Scenario: No automatic cast
    Given the last session was on "Kitchen"
    When the app is launched
    Then playback starts on the phone route
