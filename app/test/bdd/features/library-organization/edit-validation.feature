# Generated copy of features/library-organization/edit-validation.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Edit title validation
  An empty title cannot be saved.

  @wip
  Scenario: Empty title rejected
    Given the library has the book "Dune"
    When the user saves an empty title for "Dune"
    Then the save is refused
    And the title field shows an error
