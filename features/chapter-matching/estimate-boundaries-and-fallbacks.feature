@chapter-matching @domain
Feature: Estimate boundaries and fallbacks
  Very short chapters use the chapter start without scrolling.

  @wip @TXT-319
  Scenario: Very short chapter
    Given a matched chapter of 20 seconds
    When it plays
    Then the reader shows its start and does not scroll within it
