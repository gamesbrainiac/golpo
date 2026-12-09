@library-import @domain
Feature: Import a folder as one book
  A folder of audio files becomes one multi-file book ordered by natural sort of file name.

  @wip @LIB-207
  Scenario: Numeric ordering
    Given a folder with the files "Part 2.mp3", "Part 10.mp3" and "Part 1.mp3"
    When the folder is imported
    Then the book plays the parts in the order "Part 1.mp3", "Part 2.mp3", "Part 10.mp3"

  @wip @LIB-207
  Scenario: Folder with non-audio files
    Given a folder with the files "01.mp3", "02.mp3" and "cover.jpg"
    When the folder is imported
    Then the book has 2 parts
    And the book cover is "cover.jpg"

  @wip @LIB-207
  Scenario: Folder containing no audio
    Given a folder with the files "readme.txt" and "cover.jpg"
    When the folder is imported
    Then no book is created
    And the import reports that no audio was found

  @wip @LIB-207
  Scenario: Folder with subfolders
    Given a folder with the subfolders "Book A" and "Book B" that each hold audio files
    When the folder is imported
    Then a library folder is created
    And the library folder holds 2 books
