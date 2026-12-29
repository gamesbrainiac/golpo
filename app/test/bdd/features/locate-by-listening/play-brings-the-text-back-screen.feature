# Generated copy of features/locate-by-listening/play-brings-the-text-back-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Play brings the text back
  No button for it: play turns following on, pause moves nothing.

  Scenario: No position button while listening works
    Given the switch is on and the Text tab is showing
    When a pause finds the place
    Then the position button was not shown at any time

  Scenario: Back to the audio before the answer
    Given the listener has scrolled away, the text no longer follows and the book is paused
    When the listener plays and there is no answer yet
    Then the text is at the estimated place and follows the audio

  Scenario: Back to the audio without a place
    Given the listener has scrolled away, the text no longer follows and the book is paused
    When the listener plays and the result is not sure
    Then the text is at the estimated place and follows the audio

  Scenario: Play on a headset
    Given the listener has scrolled away, the text no longer follows and the book is paused
    When play is pressed on a headset
    Then the text is at the estimated place and follows the audio

  Scenario: Scrolling after play
    Given the listener has pressed play and there is no answer yet
    When the listener scrolls away and then the place is found
    Then the text stays where the listener scrolled to

  Scenario: Pause leaves a scrolled text alone
    Given the listener has scrolled away and the text no longer follows
    When the listener pauses
    Then the text stays where the listener scrolled to
