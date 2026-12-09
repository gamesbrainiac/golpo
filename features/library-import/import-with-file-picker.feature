@library-import @widget
Feature: Import audio files with the system file picker
  The user adds books by picking audio files with the system file picker.

  @wip @LIB-210
  Scenario: Pick a single supported file
    Given the app is running
    When I tap the "Add books" button
    And I pick the file "story.mp3" in the file picker
    Then a book titled "story" appears in the library

  @wip @LIB-210
  Scenario: Pick several files at once
    Given the app is running
    When I tap the "Add books" button
    And I pick 3 "m4b" files in one selection
    Then 3 books appear in the library

  @wip @LIB-210
  Scenario: Cancel the picker
    Given the app is running
    When I tap the "Add books" button
    And I dismiss the file picker without choosing a file
    Then the library is unchanged
    And I see no error message

  @wip @LIB-210
  Scenario: Add button is accessible
    Given the app is running
    When a screen reader focuses the "Add books" button
    Then the screen reader announces "Add books"
    And the "Add books" button tap target is at least 44 points
