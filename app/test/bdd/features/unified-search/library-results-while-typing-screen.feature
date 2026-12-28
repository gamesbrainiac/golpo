# Generated copy of features/unified-search/library-results-while-typing-screen.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Library results while typing screen
  The library answers at once; one line says that the plugins wait.

  Scenario: Library answers while plugins wait
    Given the library holds "Dracula" and the Search tab is open with "Mock Store"
    When the user types "dracula" and stops for 1000 ms
    Then the "In your library" section shows "Dracula"
    And the line "Plugins are searched when you stop typing" is shown with "Search now"
    And "Mock Store" was asked 0 times

  Scenario: Library results stay in place when plugins answer
    Given the library holds "Dracula" and the Search tab is open with "Mock Store"
    When the user types "dracula" and stops for 1000 ms
    Then the library result "Dracula" is still in the same place when "Mock Store" has answered

  Scenario: The line of a short query says what to do
    Given the library holds "It" and the Search tab is open with "Mock Store"
    When the user types "It" and stops for 9000 ms
    Then the line "Plugins are searched by themselves from 3 letters on" is shown with "Search now"
    And "Mock Store" was asked 0 times
    When the user activates "Search now"
    Then "Mock Store" was asked 1 times

  Scenario: No line without a plugin that can search
    Given the Search tab is open and no plugin is enabled for search
    When the user types "dracula" and stops for 1000 ms
    Then no line about waiting plugins is shown
