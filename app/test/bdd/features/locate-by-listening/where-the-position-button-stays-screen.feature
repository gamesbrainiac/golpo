# Generated copy of features/locate-by-listening/where-the-position-button-stays-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Where the position button stays
  It stays where nothing else would bring the text back or say what is missing.

  Scenario: The ear cannot work with this text
    Given the text is in a language the device cannot recognise
    When the listener opens the Text tab with the switch on
    Then the position button is beside the grey ear and brings the text back after a scroll

  Scenario: Audio chapter without a text while listening works
    Given the switch is on and the Text tab is showing
    When the audio enters a chapter without a matching text
    Then the red position button is beside the ear, and goes in the next chapter with a text
