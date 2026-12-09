@library-organization @domain
Feature: Create a bound book from several files
  Several books combine into one multi-part bound book and unbind again.

  @wip @LIB-306
  Scenario: Bind three books
    Given the current level has the books "Part A", "Part B" and "Part C"
    When the user binds the books "Part A", "Part B" and "Part C"
    Then the current level lists 1 book
    And the bound book has the parts "Part A", "Part B" and "Part C" in order

  @wip @LIB-306
  Scenario: Name the bound book
    Given the current level has the books "Part A" and "Part B"
    When binding the books "Part A" and "Part B" starts
    Then the user is asked for a title
    And the proposed title is "Part A"

  @wip @LIB-306
  Scenario: Unbind
    Given a bound book "Saga" made of the books "Part A" and "Part B" with their own metadata
    When the user unbinds the book "Saga"
    Then the current level lists the separate books "Part A" and "Part B"
    And each part keeps its own metadata
