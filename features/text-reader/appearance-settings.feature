@text-reader @domain
Feature: Appearance settings
  Font size, family, line spacing and margins are kept across books.

  @wip @TXT-212
  Scenario: Setting persists
    Given the reader settings of a first book
    When the user picks sans and relaxed spacing
    And another book's Text tab is opened
    Then that book also uses sans and relaxed spacing
