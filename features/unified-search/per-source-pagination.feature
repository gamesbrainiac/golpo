@unified-search @domain
Feature: Per-source pagination
  Each plugin section loads further pages with the token the plugin returned, and
  never reuses a token from an earlier query.

  @wip @SRD-107
  Scenario: Show more loads the next page
    Given the enabled search plugin "Paged Store" with 3 pages of 20 items
    And the user searched "dracula"
    When the user taps "Show more" in the section of "Paged Store"
    Then the plugin "Paged Store" is called with the query "dracula" and the page token "p2"
    And the new items append after the 20 existing items

  @wip @SRD-107
  Scenario: Last page hides the control
    Given the enabled search plugin "Paged Store" with 2 pages of 20 items
    And the user searched "dracula"
    When the user taps "Show more" in the section of "Paged Store"
    Then the section of "Paged Store" has no "Show more" action

  @wip @SRD-107
  Scenario: Paging failure keeps loaded items
    Given the enabled search plugin "Paged Store" whose page 2 rejects with "network"
    And the user searched "dracula"
    When the user taps "Show more" in the section of "Paged Store"
    Then the section of "Paged Store" still holds 20 items
    And its footer shows "Could not load more" with the action "Try again"

  @wip @SRD-107
  Scenario: Token from an old query is not reused
    Given the enabled search plugin "Paged Store" with 3 pages of 20 items
    And the user searched "dracula"
    When the user taps "Show more" in the section of "Paged Store"
    And the user changes the query to "stoker" before the page arrives
    Then the pending page call of "Paged Store" is cancelled
    And the plugin "Paged Store" is called with the query "stoker" and a null page token
