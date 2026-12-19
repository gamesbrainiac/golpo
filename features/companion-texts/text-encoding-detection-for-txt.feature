@companion-texts @domain
Feature: Text encoding detection for TXT
  A TXT file is decoded by byte-order mark, then strict UTF-8, then a legacy
  encoding detector, and is stored unchanged.

  @wip @TXT-105
  Scenario: UTF-8 with BOM
    Given the library contains the book "Dracula"
    When the user links the TXT fixture "utf8-bom.txt" to "Dracula"
    Then the decoded text does not start with a byte-order mark
    And the decoded text contains "café"

  @wip @TXT-105
  Scenario: Legacy encoding
    Given the library contains the book "Dracula"
    When the user links the TXT fixture "windows-1252.txt" to "Dracula"
    Then the decoded text contains the curly quotes "“Hello”"

  @wip @TXT-105
  Scenario: Binary data named .txt
    Given the library contains the book "Dracula"
    When the user links the TXT fixture "binary-named.txt" to "Dracula"
    Then the text is rejected with "This file does not look like readable text"
