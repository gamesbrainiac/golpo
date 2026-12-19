# Generated copy of features/unified-search/recent-searches-screen.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Recent searches screen
  Tapping a recent search runs it at once; each entry is spoken with its actions.

  @wip
  Scenario: Recent query reruns
    Given the Search tab shows the recent search "dracula"
    When the user taps the recent search "dracula"
    Then the search field shows "dracula"
    And every source is queried at once

  @wip
  Scenario: Recent entries are accessible
    Given a screen reader is on
    And the Search tab shows the recent search "dracula"
    When a screen reader focuses the recent search "dracula"
    Then it reads "Recent search dracula" with the actions "Search again" and "Remove"
    And each action has a target of at least 44 points
