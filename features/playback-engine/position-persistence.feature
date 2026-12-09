@playback-engine @domain
Feature: Position persistence
  The listening position is saved at least every 5 seconds while playing, and
  immediately on pause, seek, chapter change, book change, interruption and when
  the app moves to the background.

  @wip @PLY-109
  Scenario: Periodic save
    Given a book is playing
    When 5 seconds of audio pass
    Then the stored position is within 5 seconds of the current position

  @wip @PLY-109
  Scenario: Save on pause
    Given a book is playing
    When the user pauses
    Then the stored position equals the paused position

  @wip @PLY-109
  Scenario: Crash loses at most 5 seconds
    Given a book is playing
    When the process is killed
    Then the next start resumes at most 5 seconds before the kill position
