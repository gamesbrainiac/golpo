# Generated copy of features/chapter-matching/listen-from-this-chapter-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: Listen from this chapter
  A text chapter can move the audio to its matched audio chapter.

  @wip
  Scenario: Jump audio to the text
    Given audio is in chapter 4 and the reader shows text chapter 10 matched to audio chapter 10
    When the user taps "Listen from this chapter"
    Then playback seeks to the start of audio chapter 10 and the reader resumes following

  @wip
  Scenario: Not offered when already there
    When the reader shows the chapter matched to the playing audio chapter
    Then the action is not shown

  @wip
  Scenario: Unmatched text chapter
    When the reader shows a text chapter with no audio match
    Then the action is not shown and a note says "No matching audio chapter"
