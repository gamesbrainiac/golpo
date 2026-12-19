# Generated copy of features/unified-search/choosing-search-sources-screen.feature - do not edit; run tools/bdd/sync-features.sh
@unified-search @widget
Feature: Choosing search sources screen
  The sources sheet lists each searchable plugin with its domains, states the
  privacy note, and offers an accessible include toggle.

  @wip
  Scenario: Privacy note shown
    Given the search plugin "Mock Store" declares the domain "catalogue.example.org"
    And the texts plugin "Project Gutenberg" declares the domain "gutenberg.example.org"
    When the sources sheet opens
    Then it lists "Mock Store" with the domain "catalogue.example.org"
    And it lists "Project Gutenberg" with the domain "gutenberg.example.org"
    And it shows the note "Your query text is sent to the domains each included plugin declares."

  @wip
  Scenario: Toggle is accessible
    Given a screen reader is on
    And the sources sheet is open with "Mock Store" included
    When a screen reader focuses the toggle of "Mock Store"
    Then it reads "Include Mock Store in search, on"
    And the target is at least 44 points
