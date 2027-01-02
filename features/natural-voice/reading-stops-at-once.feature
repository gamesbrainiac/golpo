@natural-voice @widget
Feature: Reading stops at once
  Mirrors the requirement "Reading stops at once" of the natural-voice spec.

  @wip @VOX-201
  Scenario: Stopped while a sentence is being made
    When the listener taps "Stop reading" before the first sentence is heard
    Then nothing is heard afterwards and the book goes on if it was playing
