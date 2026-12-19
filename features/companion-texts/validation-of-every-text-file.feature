@companion-texts @domain
Feature: Validation of every text file
  Before linking, the host identifies the format by content, rejects oversize,
  unreadable and unknown files, and reports a specific reason.

  @wip @TXT-103
  Scenario: Format sniffed by content
    Given the library contains the book "Dracula"
    When the user links the fixture "sample-book.epub" renamed to "book.txt" to "Dracula"
    Then the file is treated as "EPUB"
    And the book "Dracula" has exactly 1 linked text

  @wip @TXT-103
  Scenario: Oversize file
    Given the library contains the book "Dracula"
    When the user links a file of 150 MB to "Dracula"
    Then the text is rejected with "This file is too large to link (limit 100 MB)"
    And nothing is stored

  @wip @TXT-107
  Scenario: Corrupt or empty book
    Given the library contains the book "Dracula" linked to a text
    When the user links an EPUB with no readable chapters to "Dracula"
    Then the text is rejected with "This book could not be read"
    And the previous link of "Dracula" is unchanged

  @wip @TXT-103
  Scenario: Unknown content
    Given the library contains the book "Dracula"
    When the user links a binary file with no recognised signature to "Dracula"
    Then the text is rejected with a message naming the formats "EPUB, MOBI and TXT"
