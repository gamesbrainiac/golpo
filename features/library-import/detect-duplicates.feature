@library-import @domain
Feature: Detect duplicates
  An incoming file that matches a book already in the library can be skipped, kept as a second book or replace the first.

  @wip @LIB-206
  Scenario: Same file imported twice
    Given the file "story.mp3" has been imported
    When the identical file "story.mp3" is imported again
    Then the user is asked to skip, keep both or replace

  @wip @LIB-206
  Scenario: Choose skip
    Given the file "story.mp3" has been imported
    And the book "story" has a playback position of 10 minutes
    And the identical file "story.mp3" is imported again
    When the user chooses to skip the duplicate
    Then no book is added
    And the playback position of "story" is still 10 minutes

  @wip @LIB-206
  Scenario: Replace keeps progress
    Given the file "story.mp3" has been imported
    And the book "story" has a playback position of 10 minutes
    And the book "story" is in the folder "Fiction"
    And the identical file "story.mp3" is imported again
    When the user chooses to replace the duplicate
    Then the content of the book "story" is the incoming file
    And the playback position of "story" is still 10 minutes
    And the book "story" is still in the folder "Fiction"

  @wip @LIB-206
  Scenario: Batch with many duplicates
    Given an import in which 5 files are duplicates
    When the user applies the choice "skip" to all duplicates
    Then the choice is applied to all 5 duplicates
    And the user is asked no further duplicate question
