@library-persistence @domain
Feature: Linked file references and availability
  A linked file is stored by its document reference and the grant that covers
  it, never by an absolute path, and is reported missing when it is gone or
  Golpo's access to it was removed.

  @wip @LIB-120
  Scenario: Linked file reference is stored
    When a book linked to the document "story.m4b" is saved
    Then its part stores the document reference, the covering grant, the display name, the size and the modified time
    And its part stores no absolute path

  @wip @LIB-120
  Scenario: Books copied before linking stay copied
    Given a library database from the schema version before linked files with books, parts, chapters and positions
    When the library is opened with linked files
    Then the schema is migrated and every book, part, chapter and position is intact
    And every part is recorded as copied

  @wip @LIB-121
  Scenario: Linked file moved or deleted
    Given the library holds a book linked to the document "story.m4b" at 10:00
    When the document "story.m4b" is moved or deleted outside Golpo
    Then the book "story" is flagged missing
    And the book "story" keeps its position 10:00

  @wip @LIB-121
  Scenario: Access to a linked file removed
    Given the library holds a book linked to the document "story.m4b" at 10:00
    When Golpo's access to the document "story.m4b" is removed
    Then the book "story" is flagged missing
    And the book "story" keeps its position 10:00

  @wip @LIB-223
  Scenario: Open a linked book whose access was removed
    Given the library holds a book linked to the document "story.m4b"
    And Golpo's access to the document "story.m4b" is removed
    When the book "story" is opened for playback
    Then the opening fails as missing files
