@playback-engine @domain
Feature: Playback speed
  Speed runs from 0.5x to 4.0x in steps of 0.05, with a per-book speed and a
  global default that books without their own speed use.

  @wip @PLY-107
  Scenario: Set speed in 0.05 steps
    When the user sets speed to "1.35"
    Then playback runs at speed "1.35"

  @wip @PLY-107
  Scenario: Out-of-range speed is clamped
    When a speed of "5.0" is requested
    Then speed becomes "4.0"

  @wip @PLY-107
  Scenario: Per-book speed overrides the default
    Given the global default speed is "1.0"
    And book "A" is set to speed "1.5"
    When book "A" is played and then book "B"
    Then book "A" plays at speed "1.5"
    And book "B" plays at speed "1.0"

  @wip @PLY-107
  Scenario: Changing the global default
    Given book "B" has no own speed
    When the user sets the global default to "1.25"
    Then book "B" plays at speed "1.25"
