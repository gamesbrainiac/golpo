@playback-background @domain
Feature: Becoming noisy
  Playback pauses when the current output goes away and does not resume when it
  comes back.

  Scenario: Unplug headphones
    Given a book is playing through wired headphones
    When the headphones are unplugged
    Then playback pauses

  Scenario: Bluetooth disconnects
    Given a book is playing through a Bluetooth headset
    When the headset disconnects
    Then playback pauses instead of moving to the speaker

  Scenario: Reconnect does not resume
    Given playback was paused because headphones were unplugged
    When they are plugged in again
    Then playback stays paused
