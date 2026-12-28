@unified-search @domain
Feature: Remembered plugin results
  A finished answer of a plugin is shown again for 10 minutes without asking the
  plugin, until something that could change it happens.

  Scenario: The same search is shown again without asking
    Given the enabled search plugin "Fast Store"
    And the user searched "dracula" and the results arrived
    And the user searched "emma" and the results arrived
    When the user searches "dracula"
    Then the plugin "Fast Store" was asked for "dracula" 1 time
    And the section of "Fast Store" holds results

  Scenario: Old answers are asked for again
    Given the enabled search plugin "Fast Store"
    And the user searched "dracula" and the results arrived
    When 10 minutes pass and the user searches "dracula"
    Then the plugin "Fast Store" was asked for "dracula" 2 times

  Scenario: Failed answers are not remembered
    Given the enabled search plugin "Fast Store"
    And the enabled search plugin "Failing Store" that rejects with "network"
    And the user searched "dracula" and the results arrived
    When the user searches "dracula"
    Then the plugin "Failing Store" was asked for "dracula" 2 times
    And the plugin "Fast Store" was asked for "dracula" 1 time

  Scenario: A changed plugin is asked again
    Given the enabled search plugin "Fast Store"
    And the enabled search plugin "Slow Store"
    And the user searched "dracula" and the results arrived
    When "Fast Store" is updated and the user searches "dracula"
    Then the plugin "Fast Store" was asked for "dracula" 2 times
    When the account of "Fast Store" changes and the user searches "dracula"
    Then the plugin "Fast Store" was asked for "dracula" 3 times
    And the plugin "Slow Store" was asked for "dracula" 1 time

  Scenario: Loaded pages come back
    Given the enabled search plugin "Paged Store" with 3 pages of 20 items
    And the user searched "dracula"
    And the user loaded the next page of "Paged Store"
    And the user searched "emma" and the results arrived
    When the user searches "dracula"
    Then the section of "Paged Store" holds 40 results
    And the plugin "Paged Store" was asked for "dracula" 2 times
    When the user taps "Show more" in the section of "Paged Store"
    Then the plugin "Paged Store" is called with the query "dracula" and the page token "p3"

  Scenario: A page token that is too old starts over
    Given the enabled search plugin "Paged Store" whose page 2 rejects with "network"
    And the user searched "dracula" and the results arrived
    And the user searched "emma" and the results arrived
    And the user searches "dracula"
    When the user taps "Show more" in the section of "Paged Store"
    And the page fails and the user taps "Try again" in the section of "Paged Store"
    Then the last call of "Paged Store" asks for the first page of "dracula"

  Scenario: Changing the sources asks nobody again
    Given the enabled search plugin "Fast Store"
    And the enabled search plugin "Slow Store"
    And the user searched "dracula" and the results arrived
    When the user switches "Slow Store" off and on and searches "dracula"
    Then the plugin "Fast Store" was asked for "dracula" 1 time
    And the plugin "Slow Store" was asked for "dracula" 1 time
