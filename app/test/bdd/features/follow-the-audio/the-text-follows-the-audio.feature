# Generated copy of features/follow-the-audio/the-text-follows-the-audio.feature - do not edit; run tools/bdd/sync-features.sh
@follow-the-audio @widget
Feature: The text follows the audio
  Mirrors the requirement "The text follows the audio" of the follow-the-audio spec.

  @wip
  Scenario: The mark moves with the narrator
    When the audio of a mapped part plays and the text follows
    Then the sentence being read is marked and the page moves before it leaves the screen

  @wip
  Scenario: Listen from a sentence
    When the listener chooses to listen from a sentence of a mapped part
    Then the audio continues at the start of that sentence

  @wip
  Scenario: No listening where a map exists
    When the listener presses play or pause in a mapped part
    Then the place comes from the map and the system's recogniser is not started

  @wip
  Scenario: A screen reader is not interrupted
    When a screen reader is on and the text follows the audio
    Then the change of the marked sentence is not announced
