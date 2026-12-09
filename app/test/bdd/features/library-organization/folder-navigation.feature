# Generated copy of features/library-organization/folder-navigation.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Navigate nested folders
  The title bar shows the folder path and the back control returns one level.

  @wip
  Scenario: Navigate into nested folder
    Given the library has a folder "Sci-fi" containing a folder "Classics"
    When the user opens the folder "Sci-fi"
    And the user opens the folder "Classics"
    Then the title bar shows the path "Sci-fi / Classics"
    When the user taps the back control
    Then the title bar shows the path "Sci-fi"
