# Generated copy of features/locate-by-listening/when-golpo-does-not-ask-screen.feature - do not edit; run tools/bdd/sync-features.sh
@locate-by-listening @widget
Feature: When Golpo does not ask
  Nobody is asked about what cannot work, or at the wrong moment.

  Scenario: A device that cannot listen
    Given the listener was never asked, on a device that cannot listen to this text
    When the text of a book is shown
    Then no question comes and nothing about listening is shown or said

  Scenario: The question waits
    Given the listener was never asked, on a device that is ready to listen
    When the book is open with Cover showing, and then a dialog lies over the text
    Then the question comes only when the text shows and the dialog is closed

  Scenario: A switch that is on without a permission
    Given the switch is on, and the system has no permission for Golpo
    When the text of a book is shown
    Then Golpo asks once, and the system is asked only after a yes
