# Generated copy of features/library-import/offline-imports.feature - do not edit; run tools/bdd/sync-features.sh
@library-import @widget
Feature: Imports work offline
  Every import path works without network access.

  @wip
  Scenario: Import in airplane mode
    Given the device is offline
    And the app is running
    When I tap the "Add books" button
    And I pick the file "story.m4b" in the file picker
    Then a book titled "story" appears in the library
    And the book "story" shows its embedded metadata
    And I see no error message
