@chapter-matching @domain
Feature: Auto-scroll while following
  The scroll policy keeps the estimated paragraph in view with a dead band and few, smooth moves.

  @wip @TXT-320
  Scenario: Smooth and infrequent
    Given the reader is following and the estimated paragraph is inside the comfortable zone
    When the audio advances a few seconds
    Then the reader does not scroll

  @wip @TXT-320
  Scenario: Paragraph leaves the comfortable zone
    When the estimated paragraph moves below the comfortable zone
    Then the reader scrolls once with a short ease so that paragraph sits near the upper third of the text area

  @wip @TXT-320
  Scenario: Tiny backward seek
    When the user seeks back 5 seconds and the estimated paragraph is still in view
    Then the reader does not scroll

  @wip @TXT-320
  Scenario: Reduced motion
    Given the system asks for reduced motion
    When auto-scroll is needed
    Then the reader moves without animation and with the same dead band
