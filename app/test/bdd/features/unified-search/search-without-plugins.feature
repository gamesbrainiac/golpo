# Generated copy of features/unified-search/search-without-plugins.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Search without a search plugin
  When no plugin can search, the Search tab says that it looks in the library
  and how to get a plugin.

  @wip
  Scenario: Search tab without plugins
    Given no plugin is installed
    When the user opens the Search tab with no recent searches
    Then the Search tab says "Search looks in your library. Add a plugin to search catalogues too."
    And "Add a plugin" on the Search tab opens the Plugins screen

  @wip
  Scenario: Search tab when plugins could not start
    Given the plugin host could not start with the reason "Built-in plugins are not signed for release"
    And the library has the book "Dune"
    When the user opens the Search tab with no recent searches
    Then the Search tab shows its normal explanation without "Add a plugin"
    And searching for "Dune" finds the book "Dune" in the library

  @wip
  Scenario: Add a plugin from Search is accessible
    Given no plugin is installed
    And a screen reader is on
    And the system text scale is 200%
    When the user opens the Search tab with no recent searches
    Then a screen reader reads "Search looks in your library. Add a plugin to search catalogues too."
    And "Add a plugin" is a button with a target of at least 48 points
