@locate-by-listening @widget
Feature: When Golpo listens
  A pause, the opened Text tab or a tap, and one recognition at a time.

  @wip @LOC-602
  Scenario: Pause with the text showing
    Given the switch is on and the Text tab is showing
    When the listener pauses and stays paused for one second
    Then one recognition runs for the current position

  @wip @LOC-602
  Scenario: Pause under the cover
    Given the switch is on and Cover is showing
    When the listener pauses
    Then no recognition runs

  @wip @LOC-602
  Scenario: Text tab is opened
    Given the switch is on
    When the listener changes from Cover to Text
    Then one recognition runs for the current position and playback goes on as before
