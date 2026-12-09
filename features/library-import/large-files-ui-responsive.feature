@library-import @widget
Feature: Keep the UI responsive on very large files
  Importing a file over 2 GB does not freeze the UI.

  @wip @LIB-215
  Scenario: Importing a 3 GB file
    Given the app is running
    And a 3 GB m4b file is being imported
    When I scroll the Library list
    And I tap the "Settings" destination
    Then the "Settings" tab is shown
