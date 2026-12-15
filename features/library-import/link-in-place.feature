@library-import @domain
Feature: Local imports are linked in place
  Files chosen with the file picker or the folder picker are played from where
  they are. Golpo keeps permanent read access and makes no copy; share sheet,
  zip, watched-folder and download imports are still copied.

  @wip @LIB-221
  Scenario: Picked file is linked in place
    Given the picker returns the linked document "story.m4b"
    When the linked documents are imported
    Then a book titled "story" is added whose file is the document "story.m4b"
    And no audio is written to Golpo's storage

  @wip @LIB-221
  Scenario: Access is kept after restart
    Given the picker returns the linked document "story.m4b"
    And the linked documents are imported
    When the library is reopened
    Then Golpo holds read access to the document "story.m4b"
    And the book "story" is still linked to the document "story.m4b"

  @wip @LIB-223
  Scenario: Linked book opens for playback
    Given the library holds a book linked to the document "story.m4b"
    When the book "story" is opened for playback
    Then the player receives the document reference of "story.m4b"

  @wip @LIB-229
  Scenario: Linked import reads only what it needs
    Given the picker returns a linked 1 GB m4b with title, author, cover and chapters
    When the linked documents are imported
    Then the book's title, author, cover, chapters and content hash are stored
    And less than 32 MB of the document is read

  @owner-run @wip @LIB-229
  Scenario: Linked import is quick on the reference tablet
    Given a 1 GB m4b on the Galaxy Tab S8
    When the user picks it with "Files"
    Then the book is in the library within 5 seconds of the picker closing

  @wip @LIB-221
  Scenario: Cancel a linked import
    Given a batch of 5 linked documents is importing
    When the user cancels during the third file
    Then the remaining files are not imported
    And the access taken for the cancelled documents is released
    And the first 2 books remain

  @wip @LIB-228
  Scenario: Picked file that cannot be read in place
    Given the picker returns the cloud document "remote.m4b" that cannot be read in place
    When the linked documents are imported
    Then a book titled "remote" is added whose audio is a copy in Golpo's storage
    And the summary says "remote.m4b" was copied

  @wip @LIB-226
  Scenario: Access limit reached
    Given Golpo holds as many file grants as the platform keeps, less the reserved headroom
    And the picker returns the linked document "one-more.mp3"
    When the linked documents are imported
    Then no book is added
    And the summary suggests adding the folder of "one-more.mp3" instead
    And every earlier linked book still has access to its file

  @wip @LIB-224
  Scenario: Folder is linked in place
    Given the folder picker returns a linked folder with the files "01.mp3", "02.mp3" and "03.mp3"
    When the linked folder is imported
    Then the book has 3 parts read from the linked folder
    And no audio is written to Golpo's storage
    And Golpo holds 1 access grant for the folder

  @wip @LIB-227
  Scenario: Replace a linked book
    Given the library holds a book linked to the document "story.m4b" at 10:00
    And the picker returns the linked document "story-copy.m4b" with the same content
    When the linked documents are imported and the user chooses replace
    Then the book links the document "story-copy.m4b" at 10:00 in the same folder
    And the access to "story.m4b" is released
    And the document "story.m4b" still exists
