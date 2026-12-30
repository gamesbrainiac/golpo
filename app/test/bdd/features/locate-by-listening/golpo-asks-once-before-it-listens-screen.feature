# Generated copy of features/locate-by-listening/golpo-asks-once-before-it-listens-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: Golpo asks once before it listens
  One question below the text, and what follows from its answer.

  Scenario: The text of a book is first shown
    Given the listener was never asked, on a device that is ready to listen
    When the text of a book is shown
    Then Golpo asks in one sentence that says what it does and that the audio stays on this device, and nothing listens before the answer

  Scenario: Yes to the question
    Given Golpo's question is under the text
    When the listener answers it with yes
    Then the switch is on, the question is gone and the place is found, without a further question

  Scenario: No to the question
    Given Golpo's question is under the text
    When the listener answers it with no
    Then the switch is off, nobody was asked for a permission, and the question does not come back

  Scenario: The question is left without an answer
    Given Golpo's question is under the text
    When the listener closes the player without an answer
    Then the switch is off, nobody was asked for a permission, and the question does not come back

  Scenario: Permission and language data in the same step
    Given the listener was never asked, on an Android device without the permission and the language data
    When the listener answers Golpo's question with yes
    Then the explanation comes before Android's question, then the question about language data, and after a yes to each the switch is on

  Scenario: The system's question is answered with no
    Given Golpo's question is under the text, and the system will ask for a permission
    When the listener says yes to Golpo and no to the system
    Then the switch is off, the listener reads why, and the question does not come back

  Scenario: Switched on before
    Given the listener had turned the switch on before, and the permission is there
    When the text of a book is shown
    Then no question comes, and Golpo listens
