@plugin-author-docs @tooling
Feature: Built documentation
  The built HTML is accessible and ships in the SDK package, where it opens
  without a network.

  @wip @REF-723
  Scenario: Automated accessibility check
    Given the built documentation
    When the accessibility checker runs over every built page
    Then it reports no violations

  @wip @REF-723
  Scenario: Image without alternative text
    Given the plugin author documentation source
    When a page contains an image without alternative text
    Then the build fails naming the page

  @wip @REF-724
  Scenario: Open docs offline
    Given the built documentation
    When an author with no network access runs `golpo-plugin docs`
    Then the local documentation entry page location is printed or opened

  @wip @REF-724
  Scenario: Package contains the docs
    Given the built documentation
    When the SDK package contents are listed
    Then the built docs and the Markdown sources are present
