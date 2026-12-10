# Generated copy of features/player-ui/speed-control.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Speed control
  The speed control shows the current speed and opens a picker with presets and a slider.

  @wip
  Scenario: Change speed from the picker
    When the user picks 1.75×
    Then playback speed changes and the control shows 1.75×

  @wip
  Scenario: Save as default
    Given the speed picker is open
    When the user chooses "Use for all books"
    Then the global default becomes the chosen speed
