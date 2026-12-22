# Generated copy of features/chapter-matching/unmatched-chapters-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Unmatched chapters
  Chapters without a match stay in both lists and are noted, never hidden.

  @wip
  Scenario: Unmatched text chapter is readable
    When the user opens a text chapter with no audio match
    Then it opens normally
