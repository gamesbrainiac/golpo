@chapter-matching @widget
Feature: Unmatched chapters
  Chapters without a match stay in both lists and are noted, never hidden.

  @wip @TXT-312
  Scenario: Unmatched text chapter is readable
    When the user opens a text chapter with no audio match
    Then it opens normally
