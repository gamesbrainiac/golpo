@chapter-matching @domain
Feature: Unmatched chapters
  Chapters without a match stay in both lists and are noted, never hidden.

  @wip @TXT-310
  Scenario: Entering an unmatched audio chapter
    Given the reader is following in chapter 3
    When playback enters an unmatched audio chapter
    Then the reader keeps showing chapter 3 and shows the note
