@unified-search @domain
Feature: Texts plugins in search
  Plugins that declare the texts capability are queried by default and shown in
  their own section after the audiobook sections.

  @wip @SRD-115
  Scenario: Gutenberg is queried by default
    Given a fresh install with the search plugin "Fast Store" and the texts plugin "Project Gutenberg"
    When the user searches "dracula"
    Then the plugin "Project Gutenberg" receives the query "dracula"
    And its section holds results with the badge "Free text"
    And its section comes after the section of "Fast Store"

  @wip @SRD-115
  Scenario: Text source can be excluded
    Given the enabled texts plugin "Project Gutenberg"
    And "Include in search" is switched off for "Project Gutenberg"
    When the user searches "dracula"
    Then the plugin "Project Gutenberg" receives no search call
    And the search state has no section for "Project Gutenberg"
