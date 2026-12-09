# Generated copy of features/library-organization/filter.feature - do not edit; run tools/bdd/sync-features.sh
@library-organization @widget
Feature: Filter by listening status
  The list filters by all, in progress, not started or finished.

  @wip
  Scenario: In progress filter
    Given the library has the book "Started" at 40% progress, the book "Fresh" at 0% progress and the book "Done" at 100% progress
    When the user selects the filter "In progress"
    Then only the book "Started" is listed

  @wip
  Scenario: Not started filter
    Given the library has the book "Started" at 40% progress, the book "Fresh" at 0% progress and the book "Done" at 100% progress
    When the user selects the filter "Not started"
    Then only the book "Fresh" is listed

  @wip
  Scenario: Filter with no matches
    Given the library has the book "Fresh" at 0% progress
    When the user selects the filter "Finished"
    Then a message says no books match
    And the message offers to clear the filter
