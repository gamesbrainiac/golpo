@player-ui @widget
Feature: Speed control
  The speed control shows the current speed and opens a picker with presets and a slider.

  @wip @PLY-305
  Scenario: Change speed from the picker
    When the user picks 1.75×
    Then playback speed changes and the control shows 1.75×

  @wip @PLY-305
  Scenario: Save as default
    Given the speed picker is open
    When the user chooses "Use for all books"
    Then the global default becomes the chosen speed
