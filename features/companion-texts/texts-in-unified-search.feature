@companion-texts @domain
Feature: Texts in unified search
  The Search tab queries enabled texts plugins and shows their results in a
  section per plugin below the audiobook sections.

  @wip @TXT-116
  Scenario: Text section appears
    Given the enabled search plugin "Fast Store"
    And the enabled texts plugin "Project Gutenberg"
    When the user searches "dracula"
    Then the search state has the section "Project Gutenberg" with results badged "Free text"
    And the section "Project Gutenberg" comes after the section of "Fast Store"
