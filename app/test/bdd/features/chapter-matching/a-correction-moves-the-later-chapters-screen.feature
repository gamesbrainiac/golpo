# Generated copy of features/chapter-matching/a-correction-moves-the-later-chapters-screen.feature - do not edit; run tools/bdd/sync-features.sh
@chapter-matching @widget
Feature: A correction moves the later chapters, on the screen
  The review screen says what moved and takes it back.

  Scenario: Message and Undo
    When the user corrects audio chapter 12 of 24 and the later chapters move
    Then the screen says "11 later chapters moved too" until the user taps Undo, and the old matches are back

  Scenario: Undo with a screen reader
    When a screen reader user corrects a chapter
    Then the number of moved chapters is announced and the changed row offers the action "Undo this change" without a time limit
