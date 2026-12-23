@chapter-matching @domain
Feature: Correction points are durable and clearable
  Points persist, are backed up, and are discarded only for chapters whose own match changed.

  @wip @TXT-318
  Scenario: Survive restart
    Given a chapter has two correction points
    When the app is force-quit and reopened
    Then the estimate still uses both points

  @wip @TXT-318
  Scenario: Included in backup
    When a backup is exported and restored with the text file reattached
    Then the correction points are restored

  @wip @TXT-318
  Scenario: Discarded on match change
    When the user changes audio chapter 5 to match a different text chapter
    Then the correction points of chapter 5 are removed

  @wip @TXT-318
  Scenario: Untouched chapters keep their points
    Given chapters 3 and 5 each have correction points
    When the user changes only the match of audio chapter 5
    Then the correction points of chapter 3 are unchanged
