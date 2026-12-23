@chapter-matching @domain
Feature: Estimated position inside a chapter
  Within a matched chapter the audio fraction maps to the same fraction of the counted words, never depending on speed.

  @wip @TXT-317
  Scenario: Halfway through the audio
    Given a matched chapter of 4,000 counted words
    When the audio is exactly halfway through the chapter
    Then the estimate is the paragraph containing word 2,000

  @wip @TXT-317
  Scenario: Playback speed does not matter
    Given the audio is at 50 percent of the chapter at 1.0x
    When the speed is changed to 2.0x at the same position
    Then the estimated paragraph does not change

  @wip @TXT-317
  Scenario: Excluded front matter is not counted
    Given a text chapter begins with 300 words of recognised front matter followed by 3,700 words of story
    When the audio is at 50 percent of its chapter
    Then the estimate is the paragraph containing story word 1,850
