# Generated copy of features/locate-by-listening/messages-of-the-text-tab-do-not-stay-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Messages of the Text tab do not stay
  A question waits; everything else goes by itself.

  Scenario: A question stays
    When the language data for the text is missing
    Then the question about it stays until the listener answers it

  Scenario: A no to the data of a further language counts for that language only
    Given listening is on and the language data of a book's language is missing
    When the listener answers the question about the data with "Not now"
    Then listening stays on for the other languages, the estimate serves for this one and the question does not come back, and one line says so
