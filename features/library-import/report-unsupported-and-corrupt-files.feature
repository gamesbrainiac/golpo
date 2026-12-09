@library-import @domain
Feature: Report unsupported and corrupt files
  Unsupported or unreadable files are rejected with a specific reason and never leave a partial book.

  @wip @LIB-205
  Scenario: Unsupported extension
    Given the file "notes.txt" is part of an import
    When the import runs
    Then the file "notes.txt" is skipped
    And the summary lists "notes.txt" as unsupported

  @wip @LIB-205
  Scenario: Corrupt audio
    Given the mp3 file "broken.mp3" with an unreadable header is part of an import
    When the import runs
    Then no book is added
    And the summary names "broken.mp3" with the reason "unreadable audio"

  @wip @LIB-205
  Scenario: Mixed batch
    Given a batch with 2 good files and 1 corrupt file
    When the import runs
    Then 2 books are added
    And the summary lists 1 failure
