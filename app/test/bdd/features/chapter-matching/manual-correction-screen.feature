# Generated copy of features/chapter-matching/manual-correction-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Manual correction screen
  The user reviews and edits the match chapter by chapter.

  @wip
  Scenario: Correct a mismatch
    When the user sets audio chapter 5 to text chapter 6 and returns
    Then the pair is saved as manual and the summary updates

  @wip
  Scenario: Set no match
    When the user chooses "No match" for the "Opening credits" row
    Then that chapter is unmatched and stays unmatched on re-matching

  @wip
  Scenario: Reset to automatic
    When the user taps "Reset to automatic" and confirms
    Then all manual edits are discarded and the automatic match is restored

  @wip
  Scenario: Correction screen is accessible
    When a screen reader user edits a row
    Then each row announces "Audio chapter 5, Chapter 5, matched to text chapter, Chapter 5" and the picker is operable without drag gestures at 44 pt targets
