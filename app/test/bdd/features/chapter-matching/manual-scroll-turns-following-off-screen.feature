# Generated copy of features/chapter-matching/manual-scroll-turns-following-off-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Manual scroll turns following off
  Scrolling by hand stops auto-scroll; tapping the indicator resumes it.

  @wip
  Scenario: User scrolls
    Given the reader is following
    When the user drags the text
    Then auto-scroll stops, the marker keeps tracking the estimate and the indicator is shown as off

  @wip
  Scenario: Resume
    Given following is off
    When the user taps "Estimated position"
    Then the reader scrolls to the estimated paragraph and auto-scroll resumes
