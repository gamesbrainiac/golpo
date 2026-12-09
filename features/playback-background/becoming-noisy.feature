@playback-background @domain
Feature: Becoming noisy
  Playback pauses when the current output goes away and does not resume when it
  comes back.

  @wip @PLY-204
  Scenario: Unplug headphones
    Given a book is playing through wired headphones
    When the headphones are unplugged
    Then playback pauses

  @wip @PLY-204
  Scenario: Bluetooth disconnects
    Given a book is playing through a Bluetooth headset
    When the headset disconnects
    Then playback pauses instead of moving to the speaker

  @wip @PLY-204
  Scenario: Reconnect does not resume
    Given playback was paused because headphones were unplugged
    When they are plugged in again
    Then playback stays paused
