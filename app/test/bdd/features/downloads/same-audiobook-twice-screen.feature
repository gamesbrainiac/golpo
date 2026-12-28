# Generated copy of features/downloads/same-audiobook-twice-screen.feature - do not edit; run tools/bdd/sync-features.sh
@downloads @widget
Feature: Choosing which copy of an audiobook stays
  The listener decides; Golpo never removes a copy by itself.

  Scenario: A book from before is noticed
    Given the library holds a book with the same audiobook twice
    When the app is opened on the Library tab
    Then the row of the book says that it holds the same audiobook twice

  Scenario: The choice names the copies
    Given the library holds a book with the same audiobook twice
    When the listener opens the choice of copies
    Then both copies are named and one is preselected

  Scenario: Keep both is remembered
    Given the library holds a book with the same audiobook twice
    When the listener opens the choice of copies
    And the listener confirms keeping both copies
    Then both copies stay and the notice is gone

  Scenario: Keeping one copy frees the space of the other
    Given the library holds a book with the same audiobook twice
    When the listener opens the choice of copies
    And the listener confirms the first copy
    Then only the first copy is left

  Scenario: The choice fits large text and a screen reader
    Given the library holds a book with the same audiobook twice
    When the listener opens the choice of copies at 320 points with 200 percent text
    Then every choice and button can be reached
