@audio-output @domain
Feature: Local-only audio effects
  Smart rewind applies on every output; volume boost applies only where the phone decodes
  the audio and is left off, with a note, on Cast.

  @wip @PLY-712
  Scenario: Smart rewind on Cast
    Given playback paused 2 hours on "Kitchen" at 10:00
    When the user resumes
    Then playback restarts at 9:30

  @wip @PLY-712
  Scenario: Boost on Cast
    Given volume boost is on and "Kitchen" is current
    When the book plays
    Then no boost is applied, the setting stays on and the picker notes "Boost unavailable on this output"

  @wip @PLY-712
  Scenario: Boost on AirPlay
    Given volume boost is on and an AirPlay speaker is current
    When the book plays
    Then boost is applied
