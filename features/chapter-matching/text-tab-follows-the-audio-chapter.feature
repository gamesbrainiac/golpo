@chapter-matching @domain
Feature: Text tab follows the audio chapter
  The Text tab follows the audio chapter by default and says so.

  @wip @TXT-310
  Scenario: Opening the Text tab
    Given playback is in chapter 7 and the reader is following
    When the Text tab opens
    Then it shows the estimated paragraph of text chapter 7 (its start when no estimate exists), unless a reading position was saved while the user was last reading in that same chapter and following was not active

  @wip @TXT-310
  Scenario: Playback paused
    Given playback is paused
    When the user seeks to another audio chapter
    Then the reader follows to the matched chapter
