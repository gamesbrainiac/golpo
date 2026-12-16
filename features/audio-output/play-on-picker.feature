@audio-output @widget
Feature: Play on picker
  The Output control opens a "Play on" picker with a volume control that lists the
  available outputs and follows devices as they appear and disappear.

  @wip @PLY-704
  Scenario: Open the picker on Android
    Given Android with the phone, AirPods and a Cast speaker "Kitchen" available
    When the user taps the Output control
    Then "Play on" lists each with icon, name and kind and marks the current one

  @wip @PLY-704
  Scenario: Open the picker on iOS
    Given iOS playing on AirPods with a Cast speaker "Kitchen" available
    When the user taps the Output control
    Then "Play on" lists AirPods as current, "This phone", "Kitchen" and a button that opens the system picker

  @wip @PLY-704
  Scenario: Device appears on Android
    Given Android and the picker is open
    When a wired headset is plugged in
    Then a headphones row appears without reopening

  @wip @PLY-704
  Scenario: Current route changes on iOS
    Given iOS and the picker is open
    When wired headphones are plugged in
    Then the current row changes to headphones

  @wip @PLY-704
  Scenario: Device disappears
    Given the picker lists "Kitchen"
    When the speaker goes offline
    Then its row is removed and the rest stay

  @wip @PLY-704
  Scenario: Volume in the picker
    Given the picker is open
    When the user moves the volume control
    Then the volume of the current output changes
