# Generated copy of features/app-shell/empty-states.feature - do not edit; run tools/bdd/sync-features.sh
@app-shell @widget
Feature: Empty states

  @wip
  Scenario: Empty library
    Given the app is running on the "Library" tab
    And the library contains no books
    Then the "Library" empty state is shown
    And the empty state explains how to add audiobooks
    And the empty state offers an import action
