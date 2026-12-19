# Generated copy of features/unified-search/result-rows-and-covers.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Result rows and covers
  Covers load only from the plugin's allowlisted domains and fall back to a
  placeholder; optional fields are omitted cleanly and rows scale with text.

  @wip
  Scenario: Off-allowlist cover falls back
    Given the plugin "Mock Store" declares only the cover domain "covers.example.org"
    And the Search tab shows the result "Dracula" with the coverUrl "https://other.example.net/c.jpg"
    Then the row of "Dracula" shows the placeholder
    And no request is made to "other.example.net"

  @wip
  Scenario: Missing optional fields
    Given the Search tab shows the result "Dracula" with no narrator and no duration
    Then the row of "Dracula" shows no narrator and no duration
    And the row leaves no gap

  @wip
  Scenario: Cover loading failure
    Given the cover request of the result "Dracula" exceeds 2 MB
    Then the row of "Dracula" shows the placeholder
    And the row of "Dracula" can still be tapped

  @wip
  Scenario: Rows scale with text
    Given the Search tab shows a result with a long title
    When the system text scale is 200%
    Then the title wraps up to 3 lines
    And nothing overlaps
    And the row target is at least 44 points tall
