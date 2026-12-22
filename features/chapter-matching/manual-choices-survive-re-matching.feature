@chapter-matching @domain
Feature: Manual choices survive re-matching
  Manual rows are kept where both chapters still exist.

  @wip @TXT-307
  Scenario: Audio chapters edited
    Given the user corrected chapter 5
    When the book's chapter list is re-read with the same 24 chapters
    Then the correction remains

  @wip @TXT-307
  Scenario: Chapter removed
    When a manually matched text chapter no longer exists after a text replacement
    Then its row is cleared and a notice states how many manual matches were dropped
