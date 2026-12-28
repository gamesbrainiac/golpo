@downloads @domain
Feature: The same audiobook twice in one book
  A download or an import can hold complete copies of one audiobook.

  Scenario: Two complete copies are recognised
    Given a book of two M4B files with the same 113 chapters
    When the book is checked for copies
    Then two copies are found with their format, size and length

  Scenario: A folder of files beside one file is recognised
    Given a book of one file with 12 chapters and 12 files with the same titles and lengths
    When the book is checked for copies
    Then two copies are found

  Scenario: Look-alikes are left alone
    Given books that only look like two copies
    When each of them is checked for copies
    Then no copies are found

  Scenario: The place and the bookmarks move
    Given a stored book that holds the same audiobook twice
    And the place and a bookmark are 90 seconds into chapter 5 of the second copy
    When the listener keeps the first copy
    Then the place and the bookmark are 90 seconds into chapter 5 of the kept copy

  Scenario: A match made by hand wins
    Given a stored book that holds the same audiobook twice
    And chapter 3 is matched by hand in the second copy and automatically in the first
    When the listener keeps the first copy
    Then chapter 3 keeps the match made by hand

  Scenario: Killed in the middle
    Given a stored book that holds the same audiobook twice
    When the app is killed at each step of removing the second copy
    Then the next start shows both copies unchanged or one clean copy

  Scenario: Linked files stay
    Given a linked book that holds the same audiobook twice
    When the listener keeps the first copy
    Then the second file has left the book and is still on the device

  Scenario: The book is playing
    Given a stored book that holds the same audiobook twice
    And the book is playing 90 seconds into chapter 5 of the second copy
    When the listener keeps the first copy
    Then playback goes on 90 seconds into chapter 5 of the kept copy

  Scenario: The removed copy is not fetched again
    Given a stored book that holds the same audiobook twice
    And the book came from a finished download of two files
    When the listener keeps the first copy
    Then the finished download lists one file

  Scenario: The kept file is missing
    Given a stored book that holds the same audiobook twice
    And the file of the first copy is missing
    When the listener keeps the first copy
    Then nothing is removed because a kept file is missing
