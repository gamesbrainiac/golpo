# Generated copy of features/plugin-management/book-details-candidates.feature - do not edit; run tools/bdd/sync-features.sh
@plugin-management @widget
Feature: Choosing book details from metadata plugins
  A book whose lookup kept candidates, or any book on request, opens a sheet
  of candidates; nothing changes until the user chooses one.

  @wip
  Scenario: Review kept candidates
    Given the book "dracula" has three kept candidates from "Open Library"
    When the user opens "Review details" for the book "dracula"
    Then the candidate sheet lists the three candidates best first
    And each candidate names the plugin "Open Library"

  @wip
  Scenario: Choose a candidate
    Given the book "dracula" has three kept candidates from "Open Library"
    And the user opens "Review details" for the book "dracula"
    When the user chooses the candidate "Dracula" by "Bram Stoker"
    Then the book row shows the title "Dracula" and the author "Bram Stoker"
    And the book row shows the chosen candidate's cover

  @wip
  Scenario: No metadata plugin enabled
    Given the library has the book "Dune"
    And every plugin that declares metadata is disabled
    When the user opens the actions of the book "Dune"
    Then the actions do not offer "Find details online"

  @wip
  Scenario: Candidate sheet is accessible
    Given a screen reader is on
    And the system text scale is 200%
    And the book "dracula" has three kept candidates from "Open Library"
    When the user opens "Review details" for the book "dracula"
    Then each candidate is one button announcing its title, author, year and plugin name
    And each candidate has a tap target of at least 44 points
