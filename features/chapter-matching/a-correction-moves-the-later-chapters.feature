@chapter-matching @domain
Feature: A correction moves the later chapters
  One correction is enough for an audiobook that only counts on.

  Scenario: Half chapter
    Given an audiobook with chapters 1 to 9 and a text with chapters 1 to 5, a chapter 5.5 and chapters 6 to 8
    When the user matches audio "Chapter 6" to text "Chapter 5.5"
    Then the audio chapters 7, 8 and 9 are matched to the text chapters 6, 7 and 8

  Scenario: A real name keeps its chapter
    Given an audiobook and a text that both have a chapter named "The Storm" after a half chapter
    When the user matches the audio chapter that is really the half chapter
    Then "The Storm" keeps its text chapter and the chapters around it move

  Scenario: Up to the next corrected chapter
    Given the user corrected audio chapter 8 by hand
    When the user corrects audio chapter 4
    Then only audio chapters 5, 6 and 7 move

  Scenario: Moved chapters survive re-matching
    Given a correction moved the later chapters
    When the audiobook is matched again from the start
    Then every chapter has the same match as before

  Scenario: Undo gives everything back
    Given a later chapter has correction points
    When a correction moves that chapter and the user undoes it
    Then all matches and the correction points are as they were
