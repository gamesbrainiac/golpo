@chapter-matching @domain
Feature: Manual scroll turns following off
  Auto-scroll never resumes on its own when the audio changes chapter.

  @wip @TXT-320
  Scenario: Chapter change after manual scroll
    Given the user scrolled by hand inside chapter 4
    When the audio enters chapter 5
    Then the reader does not move and following stays off
