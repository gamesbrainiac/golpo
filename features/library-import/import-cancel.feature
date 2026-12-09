@library-import @domain
Feature: Cancel an import
  Cancelling stops the batch and cleans up the file being copied.

  @wip @LIB-204
  Scenario: Cancel mid-import
    Given a batch of 5 files is importing
    When the user cancels during the third file
    Then the remaining files are not imported
    And the partially copied file is removed
    And the first 2 books remain
