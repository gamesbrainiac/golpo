# Generated copy of features/library-organization/group-by-dragging.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Group by dragging
  One tile dropped on another makes a folder of the two, or goes into the folder.

  Scenario: Group two books
    Given the library holds "Anna, Dune, Emma" in this order
    When the user drags the tile of "Emma" onto the middle of the tile of "Anna"
    Then the tiles are "New folder, Dune" in this order
    And the folder "New folder" has "Anna, Emma" in this order
    And I see the message "Emma and Anna grouped"

  Scenario: The shelf says what letting go will do
    Given the library holds "Sci-fi/, Anna, Dune, Emma" in this order
    When the user holds the tile of "Emma" over the middle of the tile of "Anna"
    Then the tile under the finger says "Group these two"
    When the user moves it over the middle of the tile of "Sci-fi"
    Then the tile under the finger says "Add to Sci-fi"
    When the user moves it over the gap before the tile of "Anna"
    Then a line shows in the gap and no tile says anything

  Scenario: Add a book to a folder
    Given the library holds "Sci-fi/, Anna, Dune" in this order
    And the folder "Sci-fi" already has "Ulysses"
    When the user drags the tile of "Dune" onto the middle of the tile of "Sci-fi"
    Then the tiles are "Sci-fi, Anna" in this order
    And the folder "Sci-fi" has "Ulysses, Dune" in this order
    And a message says that "Dune" moved to "Sci-fi"

  Scenario: Add a folder to a folder
    Given the library holds "Sci-fi/, Series/, Anna" in this order
    And the folder "Sci-fi" already has "Ulysses"
    When the user drags the tile of "Sci-fi" onto the middle of the tile of "Series"
    Then the tiles are "Series, Anna" in this order
    And the folder "Series" has "Sci-fi" in this order
    And the folder "Sci-fi" has "Ulysses" in this order

  Scenario: Group a folder with a book
    Given the library holds "Sci-fi/, Anna, Dune" in this order
    When the user drags the tile of "Sci-fi" onto the middle of the tile of "Dune"
    Then the tiles are "Anna, New folder" in this order
    And the folder "New folder" has "Dune, Sci-fi" in this order

  Scenario: The gap reorders and the middle groups
    Given the library holds "Anna, Dune, Emma" in this order
    When the user drags the tile of "Emma" into the gap before the tile of "Anna"
    Then the tiles are "Emma, Anna, Dune" in this order
    And the stored order is "Emma, Anna, Dune"

  Scenario: Only grouping in another sort order
    Given the library holds "Emma, Dune, Anna" in this order
    And the sort is "title"
    When the user holds the tile of "Emma" over the gap before the tile of "Anna"
    Then no line shows in the gap and no tile says anything
    When the user lets go
    Then the stored order is "Emma, Dune, Anna"

  Scenario: The name of a new folder is taken
    Given the library holds "New folder/, Anna, Dune" in this order
    When the user drags the tile of "Dune" onto the middle of the tile of "Anna"
    Then the tiles are "New folder, New folder 2" in this order

  Scenario: Refused because of a folder name
    Given the library holds "Series/, Classics/" in this order
    And the folder "Series" already has "Classics/"
    When the user drags the tile of "Classics" onto the middle of the tile of "Series"
    Then a message says that a folder "Classics" is there already
    And the tiles are "Series, Classics" in this order

  Scenario: Undo a grouping
    Given the library holds "Anna, Dune, Emma" in this order
    When the user drags the tile of "Emma" onto the middle of the tile of "Anna"
    And the user taps "Undo"
    Then the tiles are "Anna, Dune, Emma" in this order
    And the stored order is "Anna, Dune, Emma"

  Scenario: Hold without moving
    Given the library holds "Anna, Dune" in this order
    When the user long-presses the row of "Anna"
    Then selection mode is active with "Anna" selected
    And the stored order is "Anna, Dune"

  Scenario: Drop on the highlighted tile
    Given the folder "Sci-fi" holds "Dune, Emma" and "Dune" was played last
    And the library also holds "Anna, Walden" in this order
    When the user drags the tile of "Anna" onto the middle of the tile of "Dune"
    Then the tiles are "Dune, Sci-fi, New folder, Walden" in this order
    And the folder "New folder" has "Dune, Anna" in this order
    And the folder "Sci-fi" has "Emma" in this order

  Scenario: Drag the highlighted tile
    Given the library holds "Sci-fi/, Anna, Dune" and "Dune" was played last
    When the user drags the tile of "Dune" onto the middle of the tile of "Sci-fi"
    Then the tiles are "Dune, Sci-fi, Anna" in this order
    And the folder "Sci-fi" has "Dune" in this order

  Scenario: No dragging in filter results
    Given the library holds "Anna, Dune" in this order
    When the user selects the filter "Not started"
    And the user holds the tile of "Dune" over the middle of the tile of "Anna"
    Then no line shows in the gap and no tile says anything
    When the user lets go
    Then the stored order is "Anna, Dune"
