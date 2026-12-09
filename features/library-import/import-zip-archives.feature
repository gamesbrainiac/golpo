@library-import @domain
Feature: Import zip archives
  A zip archive is extracted and its audio imported as a book, or as a folder of books.

  @wip @LIB-208
  Scenario: Zip of one book
    Given a zip archive with 10 mp3 files
    When the zip archive is imported
    Then 1 book is added
    And the book has 10 parts

  @wip @LIB-208
  Scenario: Zip with unsafe paths
    Given a zip archive with 2 mp3 files and an entry whose path escapes the extraction directory
    When the zip archive is imported
    Then 1 book is added
    And the import reports that 1 entry was skipped

  @wip @LIB-208
  Scenario: Corrupt or password-protected zip
    Given a zip archive that cannot be read
    When the zip archive is imported
    Then no book is added
    And no partial extracted files remain
    And the import reports the file name with the reason "unreadable archive"

  @wip @LIB-208
  Scenario: Not enough free space
    Given a zip archive that extracts to 2 GB
    And the free space is 1 GB
    When the zip archive is imported
    Then extraction does not start
    And the import reports that 1 GB more space is needed
