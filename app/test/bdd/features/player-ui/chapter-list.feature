# Generated copy of features/player-ui/chapter-list.feature - do not edit; run tools/bdd/sync-features.sh
@player-ui @widget
Feature: Chapter list
  The chapter button opens a list that highlights the current chapter and jumps on tap.

  @wip
  Scenario: Open the chapter list
    Given a book with 12 chapters
    When the user taps the chapter button
    Then a list of 12 chapters opens with the current one highlighted and scrolled into view

  @wip
  Scenario: Jump to a chapter
    Given the chapter list is open
    When the user taps chapter 7
    Then playback starts at chapter 7 and the list closes
