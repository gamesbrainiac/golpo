# Generated copy of features/companion-texts/a-books-card-shows-whether-it-has-a-text.feature - do not edit; run tools/bdd/sync-features.sh
@companion-texts @widget
Feature: A book's card shows whether it has a text
  A book card in the library carries a small open-book symbol at the top end
  corner of its cover when the book has a linked text. The symbol is decoration,
  follows linking and unlinking live, never stands on a folder and is part of
  the card's spoken label.

  Scenario: Card of a book with a text
    Given the library has the book "Dracula" with a linked text
    When the library is shown
    Then the card of "Dracula" shows the text symbol at the top end corner of its cover

  Scenario: Card of a book without a text
    Given the library has the book "Dune"
    When the library is shown
    Then the card of "Dune" shows no text symbol

  Scenario: Linking and unlinking change the card
    Given the library has the book "Dune"
    And the library is shown
    When a text is linked to "Dune"
    Then the card of "Dune" shows the text symbol at the top end corner of its cover
    When the text of "Dune" is unlinked
    Then the card of "Dune" shows no text symbol

  Scenario: Folders show no text symbol
    Given the library has a folder "Sci-fi" containing 2 books with linked texts
    When the library is shown
    Then the card of the folder "Sci-fi" shows no text symbol

  Scenario: Text symbol is spoken
    Given the library has the book "Dracula" by "Bram Stoker" with a linked text
    When a screen reader focuses the card of "Dracula"
    Then the label of the card reads "Dracula, Bram Stoker, local, has a text, not started"
    And the text symbol is not a node of its own

  Scenario: Text symbol at large text size
    Given a phone 390 points wide at 200% text scale
    And the library has the book "Dracula" with a linked text
    When the library is shown
    Then the text symbol is 32 points wide and high, 8 points from the top and end edges of the cover
