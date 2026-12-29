# Generated copy of features/locate-by-listening/messages-of-the-text-tab-do-not-stay-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Messages of the Text tab do not stay
  A question waits; everything else goes by itself.

  Scenario: A question stays
    When the language data for the text is missing
    Then the question about it stays until the listener answers it
