@library-import @domain
Feature: Read embedded metadata
  Title, author, cover, chapters and duration are read from imported files and stored with the book.

  @wip @LIB-217
  Scenario: Tagged file
    Given an m4b file with the title "The Hobbit", the author "J. R. R. Tolkien", a cover image and 3 chapter markers
    When the file is imported
    Then the book title is "The Hobbit"
    And the book author is "J. R. R. Tolkien"
    And the book uses the embedded cover
    And the book exposes 3 chapters

  @wip @LIB-203
  Scenario: Untagged file
    Given the file "story.mp3" has no tags
    When the file is imported
    Then the book title is "story"
    And the book author is empty
    And the book uses a typographic fallback cover

  @wip @LIB-207
  Scenario: Multi-file book duration
    Given a folder with 3 parts that last 10, 20 and 30 minutes
    When the folder is imported
    Then the book duration is 60 minutes

  @wip @LIB-203
  Scenario: Non-UTF-8 or malformed tags
    Given the file "story.mp3" has tags in an unreadable encoding
    When the file is imported
    Then 1 book is added
    And the book title is "story"
