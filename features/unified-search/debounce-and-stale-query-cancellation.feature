@unified-search @domain
Feature: Debounce and stale query cancellation
  The library is queried 300 ms after the last keystroke and plugins 2 seconds
  after it, or all at once on submit, and anything belonging to a previous query
  is cancelled and never shown.

  Scenario: Typing is debounced
    Given the enabled search plugin "Fast Store"
    When the user types "dracu" one character at a time with 100 ms between keystrokes
    Then the library is queried once for "dracu" 300 ms after the last keystroke
    And each plugin is queried once for "dracu" 2000 ms after the last keystroke

  Scenario: A pause shorter than the wait asks no plugin
    Given the enabled search plugin "Fast Store"
    When the user types "drac", pauses for 1900 ms and types "dracula"
    And 3 seconds pass on the search clock
    Then the plugin "Fast Store" was asked for "drac" 0 times
    And the plugin "Fast Store" was asked for "dracula" 1 time

  Scenario: A short title waits for Search
    Given the enabled search plugin "Fast Store"
    When the user types "It" and stops for 10 seconds
    Then the plugin "Fast Store" was asked for "It" 0 times
    When the user searches "It"
    Then the plugin "Fast Store" was asked for "It" 1 time

  Scenario: Stale response never shows
    Given the enabled search plugin "Slow Store" that answers after 2 seconds
    And the user searched "drac"
    When the user changes the query to "dracula" before "Slow Store" answers
    And 5 seconds pass on the search clock
    Then no result of the query "drac" is shown
    And the search state holds only results for "dracula"

  Scenario: Submit skips the debounce
    Given the enabled search plugin "Fast Store"
    When the user types "dracula" and presses the search action after 100 ms
    Then every source is queried immediately
    And no second query is issued when 2000 ms have passed

  Scenario: Cancellation reaches the plugin
    Given the enabled search plugin "Slow Store" that answers after 2 seconds
    And the user searched "drac"
    When the user changes the query to "dracula" before "Slow Store" answers
    Then the pending call of "Slow Store" for "drac" is cancelled
    And the pending host operations of "Slow Store" are aborted
