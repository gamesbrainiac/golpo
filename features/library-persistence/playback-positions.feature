@library-persistence @domain
Feature: Playback positions are stored
  The last position of each book and part and the last played time are stored
  and available to the library UI.

  @wip @LIB-105
  Scenario: Position stored
    When a position of "1h 02m" is recorded for a book
    Then after restart the book shows the matching progress percent

  @wip @LIB-105
  Scenario: Position beyond duration
    When a stored position exceeds the book duration, for example after a file was replaced
    Then it is clamped to the duration

  @wip @LIB-105
  Scenario: Position write is cheap
    When positions are recorded every few seconds
    Then the library list does not visibly stutter
