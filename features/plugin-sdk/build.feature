@plugin-sdk @tooling
Feature: Single-file bundling
  golpo-plugin build produces exactly one dependency-free JavaScript bundle and
  records its hash in the manifest.

  @wip @REF-107
  Scenario: Reproducible build
    Given a plugin project declaring the capabilities "search"
    When the author builds the plugin twice
    Then both bundles are byte-identical and carry the same hash

  @wip @REF-107
  Scenario: Node built-in rejected
    Given a plugin project declaring the capabilities "search"
    And the source imports "node:fs"
    When the author runs "golpo-plugin build"
    Then the command fails
    And the output names "node:fs" and "src/index.ts"

  @wip @REF-107
  Scenario: Bundle over the size limit
    Given a plugin project declaring the capabilities "search"
    And the source embeds more than 5 MB of text
    When the author runs "golpo-plugin build"
    Then the command fails
    And the output reports the bundle size and the limit "5 MB"
