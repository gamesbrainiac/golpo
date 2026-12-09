@playback-background @domain
Feature: Audio focus and interruptions
  Playback pauses when another app or a call takes audio focus and resumes after a
  transient interruption only; a permanent loss of focus never resumes by itself.

  @wip @PLY-204
  Scenario: Phone call interrupts
    Given a book is playing
    When a call starts
    Then playback pauses and the position is saved

  @wip @PLY-204
  Scenario: Resume after the call
    Given playback was paused by a call and the call ends
    When the system signals that resuming is allowed
    Then playback resumes

  @wip @PLY-204
  Scenario: Another media app takes focus
    Given a book is playing and another app starts music
    When focus is lost permanently
    Then playback pauses and does not resume by itself

  @wip @PLY-204
  Scenario: Short notification sound
    Given a book is playing
    When a notification sound requests transient ducking
    Then the volume lowers briefly and then returns to normal
