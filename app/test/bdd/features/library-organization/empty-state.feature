# Generated copy of features/library-organization/empty-state.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Empty state
  An empty library or folder explains itself and offers the add action.

  Scenario: First launch
    When the library is opened with no books
    Then an empty state explains how to add books
    And the empty state offers the add action

  Scenario: Empty folder
    Given the library has an empty folder "Sci-fi"
    When the user opens the folder "Sci-fi"
    Then a folder-specific empty state is shown

  @wip
  Scenario: Empty library without plugins
    Given no plugin is installed
    When the library is opened with no books
    Then the empty library says "Add audiobooks from your device, or add a plugin to find books online."
    And the empty library offers "Import audiobooks" first and then "Add a plugin"
    And "Add a plugin" in the empty library opens the Plugins screen

  @wip
  Scenario: Empty library with a plugin installed
    Given the plugin "LibriVox" is enabled
    When the library is opened with no books
    Then the empty library offers only "Import audiobooks"

  @wip
  Scenario: Empty library when plugins could not start
    Given the plugin host could not start with the reason "Built-in plugins are not signed for release"
    When the library is opened with no books
    Then the empty library offers only "Import audiobooks"
    And the Library tab shows no error
