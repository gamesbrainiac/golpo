@playback-engine @domain
Feature: Multi-file books as one timeline
  A book made of several files is one continuous timeline, with position and
  duration measured across all files and no user action between files.

  @wip @PLY-104
  Scenario: Continuous playback across files
    Given a book of 3 files
    And playback is near the end of file 1
    When file 1 ends
    Then file 2 starts
    And the book position keeps increasing without reset

  @wip @PLY-104
  Scenario: Seek into a later file
    Given a book whose second file starts at "1:00:00"
    When the user seeks to "1:10:00"
    Then file 2 plays from its offset "10:00"

  @wip @PLY-104
  Scenario: File durations disagree with metadata
    Given a file whose decoded duration differs from its stored duration
    When playback reaches the end of that file
    Then the next file starts
    And the timeline is corrected to the decoded duration
