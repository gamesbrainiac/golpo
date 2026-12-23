@chapter-matching @domain
Feature: Listen from about here
  The inverse of the estimate gives the audio time of a paragraph.

  @wip @TXT-317
  Scenario: Round trip
    When the user seeks to the estimated time of a paragraph
    Then the estimate then returns the same paragraph
