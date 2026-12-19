@companion-texts @domain
Feature: One companion text per audiobook
  An audiobook has at most one linked companion text, and linking never alters
  the audiobook's files, chapters, position or metadata.

  @wip @TXT-108
  Scenario: First link
    Given the library contains the book "Dracula"
    And the book "Dracula" has no companion text
    And the playback position of "Dracula" is 1200 seconds
    When the user links the valid EPUB fixture "sample-book.epub" to "Dracula"
    Then the book "Dracula" has exactly 1 linked text
    And the playback position of "Dracula" is 1200 seconds

  @wip @TXT-108
  Scenario: Link does not alter the audiobook
    Given the library contains the book "Dracula" with edited metadata and 12 chapters
    And the playback position of "Dracula" is 1200 seconds
    When the user links the valid EPUB fixture "sample-book.epub" to "Dracula"
    And the user unlinks the text of "Dracula" and keeps the file
    Then the title, author, cover, chapters and position of "Dracula" are exactly as before
