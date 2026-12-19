# Generated copy of features/unified-search/single-search-box-screen.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Single search box screen
  With no plugin enabled for search, the Search tab shows library results and
  points to the plugin list.

  @wip
  Scenario: No eligible plugins
    Given the Search tab is open and no plugin is enabled for search
    And the library contains the book "Dracula"
    When the user searches "dracula"
    Then the "In your library" section shows "Dracula"
    And the note "Add a plugin to search catalogues" is shown
    And the note links to the plugin list
