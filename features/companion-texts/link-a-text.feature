@companion-texts @domain
Feature: Link a text
  The Link a text search covers all enabled texts plugins, grouped by plugin,
  with a format filter.

  @wip @TXT-116
  Scenario: Results grouped by plugin
    Given the enabled texts plugins "Project Gutenberg" and "Open Texts" in that order
    When the Link a text search for "Dracula Bram Stoker" is answered by both plugins
    Then the results are in 2 sections named "Project Gutenberg" and "Open Texts" in plugin management order

  @wip @TXT-116
  Scenario: Format filter
    Given the enabled texts plugin "Project Gutenberg"
    And the Link a text search for "Dracula Bram Stoker" is answered with results in the formats "EPUB" and "TXT"
    When the user selects the format filter "EPUB"
    Then only results offering "EPUB" remain
    And each remaining result shows its "EPUB" size when known
