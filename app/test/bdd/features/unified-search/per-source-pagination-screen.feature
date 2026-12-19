# Generated copy of features/unified-search/per-source-pagination-screen.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Per-source pagination screen
  The "Show more" control is named after its source and is large enough to hit.

  @wip
  Scenario: Show more is accessible
    Given a screen reader is on
    And the Search tab shows a "Show more" control in the section of "Mock Store"
    When a screen reader focuses the "Show more" control of "Mock Store"
    Then it reads "Show more results from Mock Store"
    And the target is at least 44 points
