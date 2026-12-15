# Generated copy of features/library-import/share-sheet-and-open-in.feature - do not edit; run tools/bdd/sync-features.sh
@library-import @widget
Feature: Import via share sheet and open-in
  Audio files handed to the app from other apps are imported.

  @wip
  Scenario: Share a file from another app
    Given the app is not running
    When another app shares the file "chapter.m4a" to Golpo
    Then the app opens
    And a book titled "chapter" appears in the library

  @wip
  Scenario: Share while the app is already running
    Given the app is running
    And the book list is on screen
    When another app shares the file "chapter.m4a" to Golpo
    Then a book titled "chapter" appears in the library
    And the current tab is unchanged

  @wip
  Scenario: Shared file is copied
    Given the app is running
    When another app shares the file "chapter.m4a" to Golpo
    Then the audio of the book "chapter" is a copy in Golpo's storage

  @wip
  Scenario: Shared file of unsupported type
    Given the app is running
    When another app shares the file "notes.pdf" to Golpo
    Then the library is unchanged
    And I see the message "This format is not supported"
