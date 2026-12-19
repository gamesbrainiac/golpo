@companion-texts @domain
Feature: Downloading a text through the host
  A text chosen from a plugin is fetched by the host download pipeline from the
  plugin's descriptor; the plugin never writes files.

  @wip @TXT-118
  Scenario: Successful download and link
    Given the library contains the book "Dracula"
    And the enabled texts plugin "Project Gutenberg" offers the EPUB "g345" of 1153434 bytes
    When the user links the text "g345" of "Project Gutenberg" to "Dracula"
    Then the host downloads and validates the file
    And the book "Dracula" has exactly 1 linked text
    And the companion card state of "Dracula" is "linked"

  @wip @TXT-118
  Scenario: Network drops mid-download
    Given the library contains the book "Dracula"
    And the enabled texts plugin "Project Gutenberg" offers the EPUB "g345" of 1153434 bytes
    And the text "g345" of "Project Gutenberg" is downloading for "Dracula"
    When connectivity is lost during the transfer
    Then the companion card state of "Dracula" is "Waiting for network"
    And the book "Dracula" has no linked text
    When connectivity returns
    Then the transfer resumes and the file is validated before "Dracula" is linked

  @wip @TXT-118
  Scenario: Checksum mismatch
    Given the library contains the book "Dracula"
    And the enabled texts plugin "Project Gutenberg" offers the EPUB "g345" with a wrong SHA-256
    When the user links the text "g345" of "Project Gutenberg" to "Dracula"
    Then the downloaded file is discarded
    And the book "Dracula" has no linked text
    And the companion card state of "Dracula" is "The download was damaged. Try again."

  @wip @TXT-118
  Scenario: Plugin removed mid-download
    Given the library contains the book "Dracula"
    And the enabled texts plugin "Project Gutenberg" offers the EPUB "g345" of 1153434 bytes
    And the text "g345" of "Project Gutenberg" is downloading for "Dracula"
    When the plugin "Project Gutenberg" is removed during the transfer
    Then the transfer is cancelled and the partial files are deleted
    And the companion card state of "Dracula" is "unlinked"
