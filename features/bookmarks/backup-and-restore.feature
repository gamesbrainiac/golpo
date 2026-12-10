@bookmarks @domain
Feature: Backup and restore of bookmarks
  Bookmarks are an optional section of the library backup and are restored with
  the books they belong to, including books whose file is missing.

  @wip @PLY-508
  Scenario: Restore bookmarks
    Given a backup with bookmarks for a book
    When the backup is imported and the book exists
    Then the bookmarks are restored for that book

  @wip @PLY-508
  Scenario: Bookmarks of a missing book
    Given a backup entry for a book that is marked "File missing"
    When it is restored
    Then its bookmarks are restored with it
