@app-shell @widget
Feature: Empty states

  @wip @FND-407
  Scenario: Empty library
    Given the app is running on the "Library" tab
    And the library contains no books
    Then the "Library" empty state is shown
    And the empty state explains how to add audiobooks
    And the empty state offers an import action
