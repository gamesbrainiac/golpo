@unified-search @domain
Feature: Refreshing results
  A refresh asks every plugin once more, although its answer is remembered.

  Scenario: Refresh asks the plugins again
    Given the enabled search plugin "Fast Store"
    And the user searched "dracula" and the results arrived
    When the user refreshes the results of "dracula"
    Then the plugin "Fast Store" was asked for "dracula" 2 times
