# Generated copy of features/library-organization/empty-state.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Empty state
  An empty library or folder explains itself and offers the add action.

  @wip
  Scenario: First launch
    When the library is opened with no books
    Then an empty state explains how to add books
    And the empty state offers the add action

  @wip
  Scenario: Empty folder
    Given the library has an empty folder "Sci-fi"
    When the user opens the folder "Sci-fi"
    Then a folder-specific empty state is shown
