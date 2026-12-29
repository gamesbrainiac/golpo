# Generated copy of features/library-organization/library-list.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Library list of books and folders
  The Library tab shows books and folders as rows with cover, title, author, source label and progress.

  Scenario: Book row content
    Given the library has the book "Dune" by "Frank Herbert" from the source "local" at 42% progress
    When the library is shown
    Then the row of "Dune" shows the cover
    And the row of "Dune" shows the text "Dune"
    And the row of "Dune" shows the text "Frank Herbert"
    And the row of "Dune" shows the text "local"
    And the row of "Dune" shows the text "42%"

  Scenario: A long title is shown in full
    Given the library has the book "Around the World in Eighty Days" in a column too narrow for its title on one line
    When the library is shown
    Then the title of "Around the World in Eighty Days" is shown in full on more than one line
    And the row of "Around the World in Eighty Days" is as high as its title needs

  Scenario: Fallback cover
    Given the library has a book "Dune" without a cover image
    When the library is shown
    Then the row of "Dune" shows a typographic cover with the initials "D" in the theme colours

  Scenario: Folder row
    Given the library has a folder "Sci-fi" containing 4 books
    When the library is shown
    Then the row of the folder "Sci-fi" shows the folder name
    And the row of the folder "Sci-fi" shows the item count 4

  Scenario: Folder tile shows what is in it
    Given the folder "Sci-fi" holds "Classics/, Dune, Emma, Ulysses, Walden" in this order
    When the library is opened
    Then the tile of the folder "Sci-fi" shows a folder symbol and the covers of "Dune, Emma, Ulysses"

  Scenario: Empty folder tile
    Given the library has an empty folder "Sci-fi"
    When the library is opened
    Then the tile of the folder "Sci-fi" shows the plain folder symbol

  Scenario: Row accessibility
    Given the library has the book "Dune" by "Frank Herbert" from the source "local" at 42% progress
    And the system text scale is 200%
    When a screen reader focuses the row of "Dune"
    Then the screen reader reads the title, author, progress and source of "Dune"
    And the row of "Dune" is at least 44 points high
    And the library list lays out without clipping or overlap
