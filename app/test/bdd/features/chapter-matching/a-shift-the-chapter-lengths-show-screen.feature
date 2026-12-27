# Generated copy of features/chapter-matching/a-shift-the-chapter-lengths-show-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: A shift the chapter lengths show is suggested, on the screen
  One quiet line on the card and on the review screen, with two buttons.

  Scenario: The line on the card and on the review screen
    When the chapter lengths of a linked text suggest a correction from audio chapter 6
    Then the card and the review screen say "From audio chapter 6 on, the text seems to be one chapter off." and no match has moved

  Scenario: Accepting on the card
    When the user accepts the suggested correction on the card
    Then the card says "6 later chapters moved too" and Undo there gives the old matches back

  Scenario: Leaving it
    When the user leaves the suggested correction
    Then the line is gone from the card and the review screen and no match has moved

  Scenario: The suggestion with a screen reader and large text
    When a screen reader user meets the suggested correction with text at 200% on a screen 320 points wide
    Then the sentence is read before two buttons that name their action, each at least 44 points in size
