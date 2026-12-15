# Generated copy of features/library-import/add-books-choice.feature - do not edit; run tools/bdd/sync-features.sh
@library-import @widget
Feature: Add books offers Files and Folder
  The add button lets the user add audio files, or a folder of audio files as
  one book, on Android and in both orientations.

  @wip
  Scenario: Add books offers Files and Folder
    Given the app is running
    When I tap the "Add books" button
    Then the choices "Files" and "Folder" are offered
    And each add choice has a screen reader label and a tap target of at least 44 points

  @wip
  Scenario: Add books choice in landscape
    Given the app is running in landscape on a tablet
    When I tap the "Add books" button
    Then the choices "Files" and "Folder" are fully visible and can be tapped

  @wip
  Scenario: Pick a folder on Android
    Given the app is running
    And the platform is Android
    When I tap the "Add books" button
    And I choose "Folder" and pick a folder of audio files named "Dune"
    Then a book titled "Dune" appears in the library

  @wip
  Scenario: Cancel the folder picker
    Given the app is running
    When I tap the "Add books" button
    And I choose "Folder" and dismiss the folder picker
    Then the library is unchanged
    And I see no error message
