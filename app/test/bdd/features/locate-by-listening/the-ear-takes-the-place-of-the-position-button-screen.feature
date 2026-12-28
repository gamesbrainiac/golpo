# Generated copy of features/locate-by-listening/the-ear-takes-the-place-of-the-position-button-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: The ear takes the place of the position button
  One button listens and brings the text back to the audio.

  Scenario: One button while listening works
    Given the switch is on and the Text tab is showing
    When the listener chooses "Find my place" and the place is found
    Then the position button was not shown at any time

  Scenario: Opening the text follows the audio
    Given the switch is on and the text was left at a place the listener had scrolled to
    When the listener opens the Text tab again
    Then the text is at the estimated place and follows the audio

  Scenario: Back to the audio before the answer
    Given the listener has scrolled away and the text no longer follows
    When the listener chooses "Find my place" and there is no answer yet
    Then the text is at the estimated place and follows the audio

  Scenario: Back to the audio without a place
    Given the listener has scrolled away and the text no longer follows
    When the listener chooses "Find my place" and the result is not sure
    Then the text is at the estimated place and follows the audio

  Scenario: Scrolling after the tap
    Given the listener chose "Find my place" and there is no answer yet
    When the listener scrolls away and then the place is found
    Then the text stays where the listener scrolled to
