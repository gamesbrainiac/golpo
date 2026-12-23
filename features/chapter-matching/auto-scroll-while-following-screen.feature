@chapter-matching @widget
Feature: Auto-scroll while following
  Auto-scroll works in portrait and landscape.

  @wip @TXT-321
  Scenario: Landscape
    Given the Text tab is following in landscape
    When the audio advances
    Then auto-scroll behaves as in portrait
