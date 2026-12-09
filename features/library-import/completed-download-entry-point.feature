@library-import @domain
Feature: Single import entry point for completed downloads
  The download manager hands each completed download to one import entry point.

  @wip @LIB-209
  Scenario: Completed download is added
    When a download of a book from the source "librivox" completes
    Then a book appears in the library with the source label "librivox"
    And the book records its download link

  @wip @LIB-209
  Scenario: Download goes through the same checks
    Given the file "story.mp3" has been imported
    When a completed download duplicates the book "story"
    Then the user is asked to skip, keep both or replace

  @wip @LIB-209
  Scenario: Download keeps its book id
    Given the book id "book-1" was assigned at enqueue
    And positions and bookmarks are stored under "book-1"
    When the download completes
    Then the library book has the id "book-1"
    And the book keeps those positions and bookmarks

  @wip @LIB-209
  Scenario: Repeated hand-off is idempotent
    When the idempotency key "key-1" is submitted twice
    Then the library holds 1 book
    And the second call returns the first result

  @wip @LIB-209
  Scenario: Download with supplied metadata
    Given the download file has the embedded title "Embedded Title" and no embedded author
    And the download supplies the title "Supplied Title", the author "Supplied Author" and a cover image file
    When the download completes
    Then the book title is "Embedded Title"
    And the book author is "Supplied Author"
    And the book uses the supplied cover

  @wip @LIB-209
  Scenario: Download file is corrupt
    Given a completed download whose file is unreadable
    When the download completes
    Then no book is added
    And the caller receives a failure with the reason "unreadable audio"
