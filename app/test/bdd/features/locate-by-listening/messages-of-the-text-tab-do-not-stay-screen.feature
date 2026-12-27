# Generated copy of features/locate-by-listening/messages-of-the-text-tab-do-not-stay-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Messages of the Text tab do not stay
  A reason goes by itself and can be read again; a question waits.

  Scenario: The reason goes by itself
    When "Find my place" does not find the place
    Then the reason is shown, is gone after a few seconds, and the ear keeps the not found state

  Scenario: Read the reason again
    Given the ear shows the not found state and the reason is gone
    When the listener presses the ear long
    Then the reason is shown again

  Scenario: A question stays
    When the language data for the text is missing
    Then the question about it stays until the listener answers it
