@unified-search @domain
Feature: Debounce and stale query cancellation
  Sources are queried 300 ms after the last keystroke or at once on submit, and
  anything belonging to a previous query is cancelled and never shown.

  @wip @SRD-103
  Scenario: Typing is debounced
    Given the enabled search plugin "Fast Store"
    When the user types "dracu" one character at a time with 100 ms between keystrokes
    Then each source is queried once for "dracu" 300 ms after the last keystroke

  @wip @SRD-104
  Scenario: Stale response never shows
    Given the enabled search plugin "Slow Store" that answers after 2 seconds
    And the user searched "drac"
    When the user changes the query to "dracula" before "Slow Store" answers
    And 3 seconds pass on the search clock
    Then no result of the query "drac" is shown
    And the search state holds only results for "dracula"

  @wip @SRD-103
  Scenario: Submit skips the debounce
    Given the enabled search plugin "Fast Store"
    When the user types "dracula" and presses the search action after 100 ms
    Then every source is queried immediately
    And no second query is issued when 300 ms have passed

  @wip @SRD-104
  Scenario: Cancellation reaches the plugin
    Given the enabled search plugin "Slow Store" that answers after 2 seconds
    And the user searched "drac"
    When the user changes the query to "dracula" before "Slow Store" answers
    Then the pending call of "Slow Store" for "drac" is cancelled
    And the pending host operations of "Slow Store" are aborted
