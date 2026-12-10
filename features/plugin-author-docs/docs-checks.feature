@plugin-author-docs @tooling
Feature: Documentation quality checks
  Every sample is compiled or run, every item the types and schema define is
  documented, the docs change with the API, links work and the prose follows the
  style rule.

  @wip @REF-703
  Scenario: Broken sample fails CI
    Given the plugin author documentation source
    When a sample no longer type-checks against the SDK types
    Then CI fails naming the page and line

  @wip @REF-703
  Scenario: Unmarked sample
    Given the plugin author documentation source
    When a fenced code block has no sample mark
    Then the docs check fails naming the page and line

  @wip @REF-720
  Scenario: New host function undocumented
    Given the plugin author documentation source
    When a host function is added to the types without documentation
    Then the coverage check fails naming the function

  @wip @REF-720
  Scenario: Complete coverage
    Given the plugin author documentation source
    When everything is documented
    Then the coverage check passes and prints the counts of covered items

  @wip @REF-721
  Scenario: Types change without docs
    Given the plugin author documentation source
    When a pull request changes the types and no file under `docs/plugins/`
    Then the lockstep check fails

  @wip @REF-721
  Scenario: Version banner mismatch
    Given the plugin author documentation source
    When a guide states an API version other than the one the SDK targets without marking itself as for an older version
    Then the docs check fails naming the guide

  @wip @REF-721
  Scenario: Broken link
    Given the plugin author documentation source
    When a page links to a missing page or anchor
    Then the link check fails naming the page and the link

  @wip @REF-722
  Scenario: Style violation
    Given the plugin author documentation source
    When a page contains a sentence over the configured length limit
    Then the style lint reports the page and sentence

  @wip @REF-722
  Scenario: Term defined once
    Given the plugin author documentation source
    When a guide uses a glossary term
    Then its first use links to the glossary entry
