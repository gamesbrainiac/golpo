# Generated copy of features/chapter-matching/chapters-are-matched-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Chapters are matched; positions inside them are only estimates
  Text and audio are matched by chapter; nothing is claimed below chapter level.

  @wip
  Scenario: Playback inside a chapter
    Given audio chapter 3 is matched to text chapter 3 and the text is following
    When the audio advances ten minutes within chapter 3
    Then the reader scrolls so the estimated paragraph stays in view and no sentence or word is highlighted

  @wip
  Scenario: No alignment claims
    When the match summary and the correction screen are displayed
    Then they mention chapters only and no timestamp-to-text mapping is shown
