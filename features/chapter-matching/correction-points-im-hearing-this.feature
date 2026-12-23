@chapter-matching @domain
Feature: Correction points ("I'm hearing this")
  A correction point makes the estimate piecewise linear and always monotonic.

  @wip @TXT-319
  Scenario: Add a point
    Given the estimate puts the audio at paragraph 20 while the narrator is reading paragraph 35
    When the user taps paragraph 35 and chooses "I'm hearing this"
    Then the marker moves to paragraph 35 and later positions interpolate from there to the chapter end

  @wip @TXT-318
  Scenario: Contradicting point replaces earlier points
    Given points exist at audio 10:00 to paragraph 30 and audio 20:00 to paragraph 60
    When the user marks audio 15:00 as paragraph 70
    Then the 20:00 point is replaced and the points remain increasing in both audio and text
