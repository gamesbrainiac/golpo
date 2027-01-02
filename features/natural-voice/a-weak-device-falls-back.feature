@natural-voice @widget
Feature: A weak device falls back
  Mirrors the requirement "A weak device falls back" of the natural-voice spec.

  @wip @VOX-201
  Scenario: The device is too slow
    When making two sentences in a row takes nearly as long as reading them
    Then the voice of the device goes on with the next sentence and Golpo says once that this device is too slow for the natural voice

  @wip @VOX-201
  Scenario: The voice cannot be loaded
    When the natural voice fails before the first sentence
    Then the voice of the device reads the summary from the beginning
