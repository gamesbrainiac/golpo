@plugin-author-docs @tooling
Feature: Documentation source tree and static site
  The plugin author documentation lives as Markdown under docs/plugins, reads as
  plain Markdown in the repository and builds to static HTML.

  @wip @REF-725
  Scenario: Plain Markdown is readable
    Given the plugin author documentation source
    When a reader opens "docs/plugins/README.md" in a repository viewer
    Then it lists every guide and reference page with working relative links

  @wip @REF-702
  Scenario: Static build succeeds
    Given the plugin author documentation source
    When the docs build command runs in a clean checkout
    Then a folder of static HTML is produced and the build exits successfully

  @wip @REF-702
  Scenario: Broken include fails the build
    Given the plugin author documentation source
    When a page includes the sample file "examples/missing/src/index.ts" that does not exist
    Then the build fails naming the page and the missing file
