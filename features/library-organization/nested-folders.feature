@library-organization @domain
Feature: Nested folders, creation and naming
  Folders hold books and other folders; sibling names are unique.

  @wip @LIB-304
  Scenario: Create a folder
    When the user creates a folder named "Sci-fi"
    Then an empty folder "Sci-fi" appears in the current level

  @wip @LIB-304
  Scenario: Folder name conflict
    Given the current level has a folder named "Sci-fi"
    When the user names a folder "Sci-fi" in the current level
    Then the name is rejected with a request for a different one
