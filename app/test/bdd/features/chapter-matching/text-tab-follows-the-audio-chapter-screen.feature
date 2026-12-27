# Generated copy of features/chapter-matching/text-tab-follows-the-audio-chapter-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Text tab follows the audio chapter
  The Text tab follows the audio chapter by default and says so.

  Scenario: Audio advances to the next chapter
    Given the Text tab is following and chapter 3 ends
    When playback enters chapter 4
    Then the reader shows the start of text chapter 4 (the estimated paragraph after a seek into the middle of a chapter) and announces the change politely

  Scenario: Indicator visible
    When the reader is following
    Then its icon says so by shape and accent colour, and its spoken name is "Following the audio chapter" or "Estimated position"
