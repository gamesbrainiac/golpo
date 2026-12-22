# Generated copy of features/chapter-matching/match-summary-and-confidence-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Match summary and confidence
  The result is summarised as a sentence with a count of matches to check.

  @wip
  Scenario: Full match
    When all 24 audio chapters are matched confidently
    Then the card and the correction screen show "24 of 24 audio chapters matched"

  @wip
  Scenario: Partial match
    When 20 of 24 audio chapters are matched and 3 matches are uncertain
    Then the summary reads "20 of 24 audio chapters matched, 3 to check" with a "Review chapter matches" action

  @wip
  Scenario: Summary is read by screen readers
    When a screen reader focuses the summary
    Then it reads the whole sentence including the number to check
