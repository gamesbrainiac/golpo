@chapter-matching @domain
Feature: Audiobooks without chapter metadata
  Files act as chapters; a one-file audiobook estimates only on opt-in.

  @wip @TXT-306
  Scenario: Files as chapters
    Given an audiobook of 12 MP3 files without chapter metadata and a 12-chapter text
    When the text is linked
    Then files are treated as chapters and matched in order

  @wip @TXT-319
  Scenario: Opting in to the whole-book estimate
    Given a one-file audiobook without chapters and a linked text
    When the user turns on "Estimate position over the whole book (rough)"
    Then the reader follows by whole-book word proportion with the marker, and the choice is still on after restart

  @wip @TXT-319
  Scenario: Opting out again
    Given the whole-book estimate is on
    When the user turns it off
    Then the marker and auto-scroll stop and stored correction points are kept for later

  @wip @TXT-319
  Scenario: Whole-book estimate can be corrected
    Given a one-file audiobook without chapters with the whole-book estimate on and far off
    When the user taps a paragraph and chooses "I'm hearing this"
    Then the estimate interpolates through that correction point
