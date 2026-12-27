@chapter-matching @domain
Feature: A shift the chapter lengths show is suggested
  The lengths may ask a question. They never move a chapter.

  Scenario: A half chapter is found
    Given an audiobook that counts on from a chapter 5.5 of its text
    When the lengths are compared
    Then a correction from audio chapter 6 is suggested and no match has changed

  Scenario: An interlude is found
    Given an audiobook that counts an interlude as its chapter 14
    When the lengths are compared
    Then a correction from audio chapter 14 is suggested and no match has changed

  Scenario: A correct book is left alone
    Given an audiobook with the right numbers and a text with an interlude that is not read aloud
    When the lengths are compared
    Then no correction is suggested and no match has changed

  Scenario: Books that say too little are skipped
    Given shifted audiobooks with only 7 matched chapters, a range as a title, a match set by the user, a file of unknown length and a text without word counts
    When the lengths of each are compared
    Then no correction is suggested for any of them

  Scenario: Accepting and Undo
    Given an audiobook that counts on from a chapter 5.5 of its text
    When the user accepts the suggested correction
    Then every later chapter has moved, and Undo gives the old matches back

  Scenario: A refusal is remembered for the text
    Given an audiobook that counts on from a chapter 5.5 of its text
    When the user refuses the suggested correction
    Then it is not suggested again after the app restarts
    And it is suggested again for a newly linked text
