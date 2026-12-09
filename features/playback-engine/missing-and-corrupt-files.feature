@playback-engine @domain
Feature: Missing and corrupt files
  A missing, unreadable or undecodable audio file stops playback without a crash
  and shows an error naming the book and file, with retry and skip actions.

  @wip @PLY-111
  Scenario: Missing file at start
    Given a book whose first file was deleted
    When the user taps play
    Then an error naming the file appears
    And nothing plays

  @wip @PLY-111
  Scenario: Corrupt file in the middle
    Given playback reaches a corrupt file 2 of 3
    When decoding fails
    Then playback pauses with an error
    And the player offers to skip to file 3

  @wip @PLY-111
  Scenario: Retry after restoring the file
    Given the missing-file error is shown
    When the file is restored
    And the user taps retry
    Then playback starts
