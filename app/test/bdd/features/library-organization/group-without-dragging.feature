# Generated copy of features/library-organization/group-without-dragging.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Group without dragging
  The list of folders of "Move to" begins with a folder that is still to be made.

  Scenario: Move an item to a new folder
    Given the library holds "Anna, Dune, Emma" in this order
    When the user chooses to move "Dune" to a new folder "Holiday"
    Then the tiles are "Anna, Holiday, Emma" in this order
    And the folder "Holiday" has "Dune" in this order
    And a screen reader is told that "Dune" moved to the new folder "Holiday"

  Scenario: Move several items to a new folder
    Given the library holds "Anna, Dune, Emma, Ulysses" in this order
    And the user selects the rows of "Dune", "Emma" and "Ulysses"
    When the user chooses "Move" for the selection
    And the user chooses a new folder and names it "Holiday"
    Then the folder "Holiday" has "Dune, Emma, Ulysses" in this order
    And selection mode is over

  Scenario: A taken name for a new folder
    Given the library holds "Holiday/, Anna" in this order
    When the user chooses to move "Anna" to a new folder "holiday"
    Then the dialog asks for a different name
    And the stored order is "Holiday, Anna"
