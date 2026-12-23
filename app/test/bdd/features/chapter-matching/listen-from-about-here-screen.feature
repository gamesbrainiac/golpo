# Generated copy of features/chapter-matching/listen-from-about-here-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Listen from about here
  A tapped paragraph can move the audio to its estimated time.

  @wip
  Scenario: Seek from the text
    Given audio is paused in chapter 4 and the reader shows paragraph 50 of its matched chapter
    When the user taps it and chooses "Listen from about here"
    Then the audio position moves to the estimated time of paragraph 50 and playback stays paused

  @wip
  Scenario: Unmatched text chapter offers no listen action
    When the reader shows a text chapter with no audio match
    Then "Listen from about here" is not offered
