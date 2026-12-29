@library-organization @domain
Feature: Grouping is all or nothing
  A grouping and its undo are one transaction each.

  Scenario: A grouping that fails changes nothing
    Given the current level lists the books "Dune" and "Emma" in that order
    When grouping "Emma" with "Dune" fails half way
    Then the library is exactly as it was before the grouping
    When "Emma" and "Dune" are grouped and taking it back fails half way
    Then the library is exactly as it was after the grouping
