@app-shell @widget
Feature: Leaving a text field on iPhone and iPad
  One rule at the root of the app covers every screen, sheet and dialog.

  Scenario: A field in a dialog
    Given an iPhone with a dialog open whose text field holds "Notes"
    When the user taps the title of the dialog
    Then the keyboard is closed
    And the dialog is still open with the text "Notes"
