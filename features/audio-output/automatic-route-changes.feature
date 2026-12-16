@audio-output @domain
Feature: Automatic route changes
  Audio follows a Bluetooth or wired device that connects and pauses when the current
  device disconnects, never falling back to the phone speaker by itself.

  @wip @PLY-707
  Scenario: Headphones connect
    Given a book plays on the speaker
    When the user connects Bluetooth headphones that the platform routes to
    Then audio moves to them and the indicator updates

  @wip @PLY-707
  Scenario: Current device disconnects
    Given a book plays on Bluetooth earbuds
    When they disconnect
    Then playback pauses and nothing plays on the speaker

  @wip @PLY-709
  Scenario: Cast speaker lost
    Given a book plays on a Cast speaker
    When the speaker is unplugged
    Then playback pauses on the phone at the last position and the picker shows the phone as current
