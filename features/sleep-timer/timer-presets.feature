@sleep-timer @domain
Feature: Timer presets and custom duration
  The sleep timer offers presets of 5, 10, 15, 30, 45 and 60 minutes and a custom
  duration of 1 to 720 minutes, and starts counting down when one is chosen.

  @wip @PLY-402
  Scenario: Choose a preset
    When the user picks 30 minutes
    Then a 30 minute countdown starts

  @wip @PLY-402
  Scenario: Custom duration
    When the user enters 95 minutes
    Then a 95 minute countdown starts

  @wip @PLY-402
  Scenario: Invalid custom duration
    When the user enters 0 minutes
    Then the value is rejected with a message and no timer starts
    When the user enters 721 minutes
    Then the value is rejected with a message and no timer starts
