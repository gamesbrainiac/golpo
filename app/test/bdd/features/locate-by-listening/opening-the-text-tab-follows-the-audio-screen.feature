# Generated copy of features/locate-by-listening/opening-the-text-tab-follows-the-audio-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Opening the Text tab follows the audio
  Where the listener had read before does not count.

  Scenario: Opening the text follows the audio
    Given the switch is on and the text was left at a place the listener had scrolled to
    When the listener opens the Text tab again
    Then the text is at the estimated place and follows the audio
