# Generated copy of features/chapter-matching/auto-scroll-while-following-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Auto-scroll while following
  Auto-scroll works in portrait and landscape.

  @wip
  Scenario: Landscape
    Given the Text tab is following in landscape
    When the audio advances
    Then auto-scroll behaves as in portrait
